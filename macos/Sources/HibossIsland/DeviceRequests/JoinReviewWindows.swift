// Owns the review windows and remembers requests already presented automatically.
// Explicit reviews from Devices, the status menu, and notifications share the same window.
// An automatic window comes to the front without taking the keyboard, so typing elsewhere
// can never reach it; approval stays a click.

import AppKit
import CryptoKit
import HibossKit
import SwiftUI

@MainActor
final class JoinReviewWindows: NSObject, NSWindowDelegate {
    private var windows: [String: (window: NSWindow, review: JoinRequestReview)] = [:]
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
        for (id, entry) in windows where !waiting.contains(id) && !entry.review.isDeciding {
            switch entry.review.phase {
            case .ready, .loading, .unavailable:
                entry.window.close()
            case .approved, .rejected:
                break
            }
        }
        if !defaults.bool(forKey: seededKey) {
            defaults.set(true, forKey: seededKey)
            defaults.set(Array(waiting), forKey: presentedKey)
        } else {
            defaults.set(Array(presented.intersection(waiting)), forKey: presentedKey)
        }
    }

    /// The seed's scope: the server and a digest of the token, so another boss on the same server
    /// (always another token) starts unseeded. The token itself is never stored.
    nonisolated static func scope(for config: ConnectionConfig?) -> String? {
        guard let config else { return nil }
        let digest = SHA256.hash(data: Data(config.bossToken.utf8)).prefix(12)
        return config.serverURL.absoluteString + "#" + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Closes open reviews when the connection changes. A different scope starts unseeded, so its
    /// waiting requests do not all pop up at once; a relaunch keeps the scope, so a request that
    /// arrived while HiBoss was closed still opens.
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
        let window = windows[id]?.window ?? makeWindow(id, model: model)
        if automatic {
            window.orderFrontRegardless()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    func closeAll() {
        for entry in windows.values { entry.window.close() }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value.window !== window }
    }

    private func makeWindow(_ id: String, model: JoinRequestsModel) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 580),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = model.requests.first { $0.id == id }?.deviceLabel
        window.title = host.map { L("Device request from \($0)") } ?? L("Device Requests")
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.delegate = self
        let review = JoinRequestReview(requestID: id, model: model)
        window.contentView = NSHostingView(rootView: JoinRequestSheet(review: review, model: model) {
            [weak window] in window?.close()
        })
        // Several requests at once cascade, each below the last and kept on screen.
        if windows.values.contains(where: { $0.window.isVisible }), let point = cascadePoint {
            cascadePoint = window.cascadeTopLeft(from: point)
        } else {
            window.center()
            cascadePoint = window.cascadeTopLeft(from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
        }
        windows[id] = (window, review)
        return window
    }
}
