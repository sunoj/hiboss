// Decides which sessions open the bot-channel screen, and the sidebar's latest-alert line.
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
            let title = String(MessageMarkdown.inline(event.title).characters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        }
        return nil
    }
}
