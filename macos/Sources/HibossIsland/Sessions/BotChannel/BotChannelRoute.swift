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
    static func latestAlertTitle(messages: [HistoryMessage],
                                 timestamp: (String) -> Date? = ISODate.parse) -> String? {
        var newest: [(index: Int, date: Date)] = []
        newest.reserveCapacity(alertLookback)
        for index in messages.indices where messages[index].direction != "boss_to_agent" {
            let date = timestamp(messages[index].createdAt) ?? .distantPast
            if newest.count == alertLookback {
                guard date > newest[alertLookback - 1].date else { continue }
                newest.removeLast()
            }
            // Insert after existing ties to preserve the stable ordering of the original feed.
            let insertion = newest.firstIndex { $0.date < date } ?? newest.endIndex
            newest.insert((index, date), at: insertion)
        }
        for candidate in newest {
            let message = messages[candidate.index]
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
