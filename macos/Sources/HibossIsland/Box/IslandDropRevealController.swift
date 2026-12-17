// Observes mouse events to reveal an ordered-out Island without intercepting input.
// Exports IslandDropRevealController, using one-shot dwell and hide deadlines.
// Dependencies: AppKit, Combine, IslandDropRevealPolicy, BoxDropHostingView and IslandDropPreference.

import AppKit
import Combine
import HibossKit

@MainActor
final class IslandDropRevealController {
    private let panel: NSPanel
    private let pointerLocation: () -> NSPoint
    private let screens: () -> [IslandGeometry]
    private let screenDidChange: (IslandGeometry) -> Void
    private var policy = IslandDropRevealPolicy()
    private var monitors: [Any] = []
    private var pending: DispatchWorkItem?
    private var scheduledDeadline: TimeInterval?
    private var geometry: IslandGeometry?
    private var pointerIsInside = false
    private var enabledObservation: AnyCancellable?
    private(set) var isEnabled = false

    init(
        panel: NSPanel,
        host: BoxDropHostingView,
        pointerLocation: @escaping () -> NSPoint = { NSEvent.mouseLocation },
        screens: @escaping () -> [IslandGeometry] = { NSScreen.screens.map(\.islandGeometry) },
        screenDidChange: @escaping (IslandGeometry) -> Void = { _ in }
    ) {
        self.panel = panel
        self.pointerLocation = pointerLocation
        self.screens = screens
        self.screenDidChange = screenDidChange
        panel.acceptsMouseMovedEvents = true
        host.activityDidChange = { [weak self] popover, uploading in
            self?.send(.activity(popover: popover, uploading: uploading))
        }
        enabledObservation = host.settings.islandDrop.$isEnabled.removeDuplicates()
            .sink { [weak self] in self?.setEnabled($0) }
    }

    /// Mouse monitors exist only while the feature is on, so an idle Mac pays nothing for it.
    private func setEnabled(_ enabled: Bool) {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        isEnabled = enabled
        guard enabled else { return send(.dismiss) }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            self?.refreshPointer()
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.refreshPointer()
            return event
        }) { monitors.append(local) }
    }

    isolated deinit {
        pending?.cancel()
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
    }

    func setPresentation(island: Bool, question: Bool) {
        send(.presentation(island: island, question: question))
    }

    func refreshPointer() {
        pointerMoved(to: pointerLocation())
    }

    static func hotZone(on screen: NSRect) -> NSRect {
        IslandGeometry(screenFrame: screen).hotZone
    }

    func pointerMoved(to point: NSPoint) {
        guard isEnabled else { return }
        let target = IslandGeometry.screen(containing: point, in: screens())
        pointerIsInside = false
        if geometry != target {
            send(.pointer(inHotZone: false))
            geometry = target
            if let target { screenDidChange(target) }
        }
        let shown = policy.visibility == .dropTarget
        pointerIsInside = target?.revealZoneContains(point, dropTargetShown: shown) == true
        send(.pointer(inHotZone: pointerIsInside))
    }

    private func send(_ event: IslandDropRevealPolicy.Event) {
        let before = policy.visibility
        policy.send(event, at: ProcessInfo.processInfo.systemUptime)
        switch policy.visibility {
        case .hidden:
            if panel.isVisible { panel.orderOut(nil) }
        case .dropTarget:
            if let geometry,
                before != .dropTarget || (panel.frame != geometry.collapsedFrame && pointerIsInside) {
                showDropTarget(in: geometry.collapsedFrame)
            }
        case .question:
            break
        }
        scheduleDeadline()
    }

    private func showDropTarget(in frame: NSRect) {
        let wasVisible = panel.isVisible
        panel.setFrame(frame, display: false)
        if !wasVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = AppConstants.Island.animationDuration * 0.7
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 1
        }
    }

    private func scheduleDeadline() {
        guard scheduledDeadline != policy.nextDeadline else { return }
        pending?.cancel()
        pending = nil
        scheduledDeadline = policy.nextDeadline
        guard let deadline = scheduledDeadline else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.scheduledDeadline = nil
            self.refreshPointer()
            self.send(.deadline)
        }
        pending = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(0, deadline - ProcessInfo.processInfo.systemUptime), execute: work
        )
    }
}
