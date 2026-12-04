// Decides which sessions open the bot-channel screen, and the sidebar's latest-alert line (the fallback
// until the handled state loads; then the latest unhandled alert from ChannelAlertsStore).
// An integration is known by its agent's kind; a webhook message (`metadata.source`) is the
// fallback for servers or caches without the kind. Exports BotChannelRoute.
// Dependencies: Foundation, HibossKit HistoryMessage, BotEvent and MessageMarkdown.

import Foundation
import HibossKit

enum BotChannelRoute {
    static func isIntegration(agentName: String?, messages: [HistoryMessage],
                              isIntegrationAgent: (String) -> Bool) -> Bool {
        if let agentName, isIntegrationAgent(agentName) { return true }
        return messages.contains { $0.metadata?.source == "webhook" }
    }

    /// How many of the newest messages the sidebar reads for an alert title.
    static let alertLookback = 30

    /// The newest warning or critical event's title, plain text; nil when none is recent.
    /// Uses the server's stamped class when present, so most messages are not parsed.
    static func latestAlertTitle(messages: [HistoryMessage]) -> String? {
        let newest = messages.filter { $0.direction != "boss_to_agent" }
            .sorted { (ISODate.parse($0.createdAt) ?? .distantPast) > (ISODate.parse($1.createdAt) ?? .distantPast) }
            .prefix(alertLookback)
        for message in newest {
            if let stamped = message.metadata?.channelClass, stamped.kind != .alert { continue }
            let event = BotEvent(message: message)
            guard event.kind == .alert else { continue }
            return plain(event.title)
        }
        return nil
    }

    /// The sidebar caption: the latest unhandled alert once the handled state has loaded (nil when every
    /// alert is handled); until then the latest alert among the loaded messages.
    @MainActor
    static func sidebarAlert(sessionID: String, messages: [HistoryMessage], alerts: ChannelAlertsStore?) -> String? {
        guard let alerts, alerts.hasLoaded else { return latestAlertTitle(messages: messages) }
        return alerts.latestUnhandled(sessionID: sessionID).flatMap { plain($0.title) }
    }

    /// An alert title as plain text for one caption line; nil when nothing is left.
    static func plain(_ title: String) -> String? {
        let text = String(MessageMarkdown.inline(title).characters).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
