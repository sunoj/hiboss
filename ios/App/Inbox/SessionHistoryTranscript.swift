// Projects cached boss history into the same message rows as the live session transcript.
// Exports SessionHistoryTranscript; session membership follows SessionGrouping exactly.
// Dependencies: HibossKit HistoryMessage, SessionEvent, and chronological message dates.

import HibossKit
import Foundation

enum SessionHistoryTranscript {
    static func events(sessionID: String, messages: [HistoryMessage]) -> [SessionEvent] {
        messages.enumerated()
            .filter { SessionGrouping.sessionKey(for: $0.element) == sessionID }
            .sorted {
                let left = $0.element.createdDate ?? .distantPast
                let right = $1.element.createdDate ?? .distantPast
                return left == right ? $0.offset < $1.offset : left < right
            }
            .enumerated()
            .map { index, entry in
                let message = entry.element
                let automatic = message.metadata?.isAutoDefault == true
                var metadata: [String: AnyJSON] = ["auto_default": .bool(automatic)]
                if let reason = message.metadata?.dismissed {
                    metadata["dismissed"] = .string(reason.rawValue)
                }
                return SessionEvent(
                    id: "history-\(message.id.rawValue)", sessionId: sessionID, sequence: index + 1,
                    kind: "message", direction: message.direction, actorName: message.agentName,
                    messageId: message.id.rawValue,
                    payload: .object([
                        "body": .string(message.body),
                        "metadata": .object(metadata),
                    ]),
                    createdAt: message.createdAt
                )
            }
    }
}
