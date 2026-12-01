// Resolves HIBOSS_DEMO_* launch flags into a single exclusive deep-link.
// Exports: DemoLaunchRoute, its env parser, and the demo notification tap (RootTabView + tests).
// Dependencies: Foundation, HibossKit MessageID.

import Foundation
import HibossKit

/// Screenshot / UI-test deep-links. Exactly one wins; bare `HIBOSS_DEMO=1` is `.none`.
enum DemoLaunchRoute: Equatable {
    case none
    case open(MessageID)
    case notification(MessageID)
    case notificationPreview(MessageID)
    case session(id: String, label: String)
    case resolved
    case panel(String)
    case joinRequest(String)

    /// Precedence: JOIN → PANEL → PREVIEW → NOTIFICATION → OPEN → RESOLVED → BOT → SESSION.
    /// SESSION must not shadow RESOLVED when
    /// a stale `launchctl setenv HIBOSS_DEMO_SESSION` is still on the simulator —
    /// that leak is what sent every UI test into the prod-release transcript.
    static func resolve(env: [String: String] = ProcessInfo.processInfo.environment) -> DemoLaunchRoute {
        if let id = env["HIBOSS_DEMO_JOIN_REQUEST"], !id.isEmpty { return .joinRequest(id) }
        if let id = env["HIBOSS_DEMO_PANEL_OPEN"], !id.isEmpty { return .panel(id) }
        if let id = env["HIBOSS_DEMO_NOTIFICATION_PREVIEW"], !id.isEmpty {
            return .notificationPreview(MessageID(rawValue: id))
        }
        if let id = env["HIBOSS_DEMO_NOTIFICATION_OPEN"], !id.isEmpty {
            return .notification(MessageID(rawValue: id))
        }
        if let id = env["HIBOSS_DEMO_OPEN"], !id.isEmpty {
            return .open(MessageID(rawValue: id))
        }
        if env["HIBOSS_DEMO_RESOLVED"] == "1" {
            return .resolved
        }
        if let bot = env["HIBOSS_DEMO_BOT"], !bot.isEmpty {
            return .session(id: DemoBotChannel.sessionID, label: DemoBotChannel.agentName(variant: bot))
        }
        if env["HIBOSS_DEMO_SESSION"] == "1" {
            return .session(id: "sess-deploy", label: "prod-release")
        }
        return .none
    }
}

extension AppRouter {
    /// Demo notification tap; `HIBOSS_DEMO_NOTIFICATION_DELAY_MS` lets a test open a cover first.
    func openDemoNotification(_ id: MessageID) {
        let delay = Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_NOTIFICATION_DELAY_MS"] ?? "") ?? 0
        guard delay > 0 else { return open(messageID: id.rawValue) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delay))
            open(messageID: id.rawValue)
        }
    }

    /// Sends the dismissal signal without switching tabs, so a test can observe the presenter.
    func scheduleDemoSessionTakeover() {
        let override = ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSION_TAKEOVER_DELAY_MS"]
        guard let delay = override.flatMap(Int.init), delay > 0 else { return }
        Task {
            do { try await Task.sleep(for: .milliseconds(delay)) }
            catch { return }
            takeover.send()
        }
    }
}

extension RootTabView {
    /// Playback gating and demo routing share these tab indices.
    static let homeTab = 0
    static let activityTab = 1
    static let boxTab = 2
    static let progressTab = 3

    /// Demo and UI tests open one tab. Anything else, including an absent value, stays on Today.
    static var launchTab: Int {
        switch ProcessInfo.processInfo.environment["HIBOSS_TAB"] {
        case "sessions": activityTab
        case "box": boxTab
        case "progress": progressTab
        default: homeTab
        }
    }
}
