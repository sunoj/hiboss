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
        dismissed: DismissReason? = nil, at created: String = Date().ISO8601Format()
    ) -> HistoryMessage {
        HistoryMessage(
            id: MessageID(rawValue: "r-\(parent.id.rawValue)"), body: choice, agentName: parent.agentName,
            direction: "boss_to_agent", status: "sent", priority: "normal",
            channel: "api", mode: "async", replyTo: parent.id.rawValue,
            metadata: MessageMetadata(options: [], source: source, isAutoDefault: automatic,
                                      dismissed: dismissed),
            createdAt: created,
            sessionId: parent.sessionId, targetSessionId: parent.sessionId ?? parent.targetSessionId,
            sessionLabel: parent.sessionLabel, sessionBranch: parent.sessionBranch,
            sessionStatus: parent.sessionStatus
        )
    }
}

extension DemoBossAPI: AskDismissing {
    func dismiss(_ messageID: MessageID, reason: DismissReason) async throws -> ReplyOutcome {
        try await record(messageID, choice: reason.replyBody, dismissed: reason)
    }

    /// `HIBOSS_DEMO_REPLY_DELAY_MS` holds each reply in flight so its disabled state can be seen.
    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome {
        try await record(messageID, choice: choice, dismissed: nil)
    }

    private func record(_ messageID: MessageID, choice: String,
                        dismissed: DismissReason?) async throws -> ReplyOutcome {
        let delay = Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_REPLY_DELAY_MS"] ?? "") ?? 0
        if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_REPLY_FAILS"] == "1" {
            throw DemoConnectionError.failed
        }
        guard let index = messages.firstIndex(where: { $0.id == messageID }) else {
            return .accepted
        }
        let parent = messages[index]
        messages[index] = DemoFixtures.answered(parent)
        messages.append(DemoFixtures.bossReply(to: parent, choice: choice, source: "ios",
                                               dismissed: dismissed))
        return .accepted
    }
}
