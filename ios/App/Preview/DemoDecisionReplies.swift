// Reply fixtures for the demo's in-memory decisions and transcripts.
// Dependencies: Foundation dates and HibossKit's history models.

import Foundation
import HibossKit

extension DemoFixtures {
    static func answered(_ parent: HistoryMessage) -> HistoryMessage {
        HistoryMessage(
            id: parent.id, body: parent.body, agentName: parent.agentName,
            direction: parent.direction, status: "replied", priority: parent.priority,
            channel: parent.channel, mode: parent.mode, type: parent.type,
            replyTo: parent.replyTo, metadata: parent.metadata, expiresAt: parent.expiresAt,
            createdAt: parent.createdAt, sessionId: parent.sessionId,
            targetSessionId: parent.targetSessionId, sessionLabel: parent.sessionLabel,
            sessionBranch: parent.sessionBranch, sessionStatus: parent.sessionStatus
        )
    }

    /// `automatic` is the historical timeout shape: `auto_default: true` with source `api`.
    static func bossReply(
        to parent: HistoryMessage, choice: String, source: String, automatic: Bool = false,
        at created: String = Date().ISO8601Format()
    ) -> HistoryMessage {
        HistoryMessage(
            id: MessageID(rawValue: "r-\(parent.id.rawValue)"), body: choice, agentName: parent.agentName,
            direction: "boss_to_agent", status: "sent", priority: "normal",
            channel: "api", mode: "async", replyTo: parent.id.rawValue,
            metadata: MessageMetadata(options: [], source: source, isAutoDefault: automatic),
            createdAt: created,
            sessionId: parent.sessionId, targetSessionId: parent.sessionId ?? parent.targetSessionId,
            sessionLabel: parent.sessionLabel, sessionBranch: parent.sessionBranch,
            sessionStatus: parent.sessionStatus
        )
    }
}
