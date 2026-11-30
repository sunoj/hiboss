// Decides whether a session belongs to an integration (webhook bot) and so opens BotChannelView.
// Exports BotChannelRoute. The sender's agent kind decides first, so an empty channel opens here too;
// a message the server marked `metadata.source == "webhook"` is the fallback (older servers, agents
// not loaded yet).
// Dependencies: HibossKit AgentAvatarStore, SessionEvent and HistoryMessage.

import HibossKit

enum BotChannelRoute {
    @MainActor
    static func isIntegration(agent: String?, agents: AgentAvatarStore?, events: [SessionEvent],
                              messages: [HistoryMessage]) -> Bool {
        if let agent, agents?.isIntegration(name: agent) == true { return true }
        return messages.contains { $0.metadata?.source == "webhook" }
            || events.contains { event in
                event.kind == "message"
                    && event.payload?.objectValue?["metadata"]?.objectValue?["source"]?.stringValue == "webhook"
            }
    }
}
