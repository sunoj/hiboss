// A message the Watch shows in full, and what a tapped notification or Live Activity opens.
// Exports WatchMessage, WatchMessageRequest and WatchOpening. Compiled into both apps;
// depends on Foundation and UserNotifications.

import Foundation
import UserNotifications

/// One message as the Watch shows it: the iPhone's copy, or a notification's text until then.
struct WatchMessage: Codable, Equatable, Sendable {
    let id: String
    /// The line the agent sent.
    let title: String
    /// The Markdown details, at most `WatchWire.contentLimit` characters.
    let content: String?
    /// "Agent · project", as the iPhone shows it.
    let origin: String
    let sentAt: Date?
    /// False when only the notification's shortened text is known.
    let complete: Bool
}

/// The Watch asks the iPhone for one message.
struct WatchMessageRequest: Codable, Equatable, Sendable {
    let messageID: String
}

/// What the Watch opens for a tapped notification or Live Activity.
struct WatchOpening: Equatable, Sendable {
    let messageID: String
    /// The option a notification button named. The Watch shows it on the confirm sheet; it never
    /// sends it without the boss's Send.
    let choice: String?
    /// The notification's own text, shown until the iPhone sends the message.
    let seed: WatchMessage?

    /// `PushManager`'s Approve button, the decision's first option.
    static let approveAction = "HIBOSS_APPROVE"

    /// What a notification tap opens; nil when it names no message or the action opens nothing.
    static func notification(_ content: UNNotificationContent, action: String, date: Date) -> WatchOpening? {
        guard action == UNNotificationDefaultActionIdentifier || action == approveAction,
              let id = content.userInfo["messageId"] as? String, !id.isEmpty else { return nil }
        let options = content.userInfo["options"] as? [String] ?? []
        return WatchOpening(messageID: id, choice: action == approveAction ? options.first : nil,
                            seed: seed(id, content, date: date))
    }

    /// A tapped decision Live Activity, by its `DecisionActivityRoute` link.
    static func link(_ url: URL) -> WatchOpening? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "hiboss", parts.host == "message", parts.path.isEmpty,
              let id = parts.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty
        else { return nil }
        return WatchOpening(messageID: id, choice: nil, seed: nil)
    }

    /// The push's message snapshot when the server attached it (it is complete), otherwise the
    /// alert: its body is cut at 150 characters and its subtitle holds the start of the details.
    private static func seed(_ id: String, _ content: UNNotificationContent, date: Date) -> WatchMessage? {
        if let snapshot = content.userInfo["message"] as? [String: Any], let body = snapshot["body"] as? String {
            let project = nonEmpty(snapshot["session_label"]) ?? nonEmpty(snapshot["session_branch"])
            let details = (snapshot["metadata"] as? [String: Any])?["content"] as? String
            return WatchMessage(
                id: id, title: body, content: WatchWire.clip(details, to: WatchWire.contentLimit),
                origin: [nonEmpty(snapshot["agent_name"]), project].compactMap { $0 }.joined(separator: " · "),
                sentAt: date, complete: true)
        }
        guard !content.body.isEmpty else { return nil }
        return WatchMessage(id: id, title: content.body, content: nonEmpty(content.subtitle),
                            origin: content.title, sentAt: date, complete: false)
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        return text
    }
}
