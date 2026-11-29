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
    private var cascadePoint: NSPoint?
    private let defaults: UserDefaults
    private let presentedKey = "joinRequests.presented"
    private let seededKey = "joinRequests.presentedSeeded"
    private let scopeKey = "joinRequests.scope"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var count: Int { windows.count }

    /// Called after every successful load, before new requests are announced. The first load
    /// for an account treats what is already waiting as seen, so only later arrivals open on
    /// their own; later loads forget requests that are no longer waiting.
    func loaded(pending: [String]) {
        let waiting = Set(pending)
        if !defaults.bool(forKey: seededKey) {
            defaults.set(true, forKey: seededKey)
            defaults.set(Array(waiting), forKey: presentedKey)
        } else {
            defaults.set(Array(presented.intersection(waiting)), forKey: presentedKey)
        }
    }

    /// Closes open reviews when the connection changes. Only a different server starts unseeded,
    /// so its waiting requests do not all pop up at once; a relaunch or a new token for the same
    /// server keeps what was seen, and a request that arrived while HiBoss was closed still opens.
    func enterScope(_ scope: String?) {
        closeAll()
        guard let scope, scope != defaults.string(forKey: scopeKey) else { return }
        defaults.set(scope, forKey: scopeKey)
        defaults.removeObject(forKey: seededKey)
        defaults.removeObject(forKey: presentedKey)
    }

    private var presented: Set<String> { Set(defaults.stringArray(forKey: presentedKey) ?? []) }

    func present(_ id: String, automatic: Bool, model: JoinRequestsModel) {
        if automatic && (presented.contains(id) || !defaults.bool(forKey: seededKey)) { return }
        defaults.set(Array(presented.union([id])), forKey: presentedKey)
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
        // Several requests at once cascade, each below the last and kept on screen.
        if windows.values.contains(where: \.isVisible), let point = cascadePoint {
            cascadePoint = window.cascadeTopLeft(from: point)
        } else {
            window.center()
            cascadePoint = window.cascadeTopLeft(from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
        }
        windows[id] = window
        return window
    }
}
