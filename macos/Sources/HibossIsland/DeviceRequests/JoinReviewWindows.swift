// Owns the review windows and remembers requests already presented automatically.
// Explicit reviews from Devices, the status menu, and notifications share the same window.
// An automatic window comes to the front without taking the keyboard, so typing elsewhere
// can never reach it; approval stays a click.

import AppKit
import HibossKit
import SwiftUI

@MainActor
final class JoinReviewWindows: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private let defaults: UserDefaults
    private let presentedKey = "joinRequests.presented"
    private let seededKey = "joinRequests.presentedSeeded"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var count: Int { windows.count }

    func present(_ id: String, automatic: Bool, model: JoinRequestsModel) {
        let pending = Set(model.requests.map(\.id))
        // Only requests still waiting are remembered, so the list cannot grow without bound.
        var presented = Set(defaults.stringArray(forKey: presentedKey) ?? []).intersection(pending)
        // The first launch with this feature treats requests already waiting as seen: only
        // requests that arrive afterwards open on their own.
        if automatic && !defaults.bool(forKey: seededKey) {
            defaults.set(true, forKey: seededKey)
            defaults.set(Array(presented.union(pending)), forKey: presentedKey)
            return
        }
        if automatic && presented.contains(id) { return }
        presented.insert(id)
        defaults.set(Array(presented), forKey: presentedKey)
        let window = windows[id] ?? makeWindow(id, model: model)
        if automatic {
            window.orderFrontRegardless()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    func closeAll() {
        for window in Array(windows.values) { window.close() }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
    }

    private func makeWindow(_ id: String, model: JoinRequestsModel) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 580),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = model.requests.first { $0.id == id }?.deviceLabel
        window.title = host.map { L("Device request from \($0)") } ?? L("Device Requests")
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: JoinRequestSheet(requestID: id, model: model) {
            [weak window] in window?.close()
        })
        window.center()
        // Several requests at once cascade instead of stacking exactly on one another.
        if let last = windows.values.first(where: { $0.isVisible }) {
            window.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 28, y: last.frame.maxY - 28))
        }
        windows[id] = window
        return window
    }
}
