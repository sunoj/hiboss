// Owns the review windows and remembers requests already presented automatically.
// Explicit reviews from Devices, the status menu, and notifications share the same window.

import AppKit
import HibossKit
import SwiftUI

@MainActor
final class JoinReviewWindows: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private let defaults: UserDefaults
    private let presentedKey = "joinRequests.presented"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var count: Int { windows.count }

    func present(_ id: String, automatic: Bool, model: JoinRequestsModel) {
        var presented = Set(defaults.stringArray(forKey: presentedKey) ?? [])
        if automatic && presented.contains(id) { return }
        if presented.insert(id).inserted {
            defaults.set(Array(presented), forKey: presentedKey)
        }
        let window = windows[id] ?? makeWindow(id, model: model)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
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
        window.title = L("Device Requests")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: JoinRequestSheet(requestID: id, model: model) {
            [weak window] in window?.close()
        })
        window.center()
        windows[id] = window
        return window
    }
}
