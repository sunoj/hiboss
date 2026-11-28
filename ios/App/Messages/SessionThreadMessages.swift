// Joins loaded history with uncached live message events for the session conversation.
// Exports SessionThreadMessages; the live input snapshot supplies answerable decision payloads.

import Foundation
import HibossKit

enum SessionThreadMessages {
    static func messages(sessionID: String, history: [HistoryMessage],
                         events: [SessionEvent], requiredInputs: [HistoryMessage] = []) -> [HistoryMessage] {
        var messages = MessageThread.fold(history).flatMap { thread in
            let rootSession = SessionGrouping.sessionKey(for: thread.message)
            return ([thread.message] + thread.entries).filter { message in
                let scope = SessionGrouping.sessionKey(for: message)
                // Older unscoped replies inherit their root's session.
                if scope == SessionGrouping.directSessionID, message.id != thread.id {
                    return rootSession == sessionID
                }
                return scope == sessionID
            }
        }
        let eventIDs = Set(events.filter { $0.kind == "message" }.map { $0.messageId ?? $0.id })
        var positions = Dictionary(messages.enumerated().map { ($0.element.id, $0.offset) },
                                   uniquingKeysWith: { first, _ in first })
        for input in requiredInputs {
            if let index = positions[input.id] {
                if !messages[index].hasClosedDecisionStatus { messages[index] = input }
                continue
            }
            let scope = SessionGrouping.sessionKey(for: input)
            guard scope == sessionID
                    || (scope == SessionGrouping.directSessionID && eventIDs.contains(input.id.rawValue))
            else { continue }
            positions[input.id] = messages.count
            messages.append(input)
        }
        var loaded = Set(messages.map { $0.id.rawValue })
        for event in events where event.kind == "message" {
            let id = event.messageId ?? event.id
            guard loaded.insert(id).inserted else { continue }
            let payload = event.payload?.objectValue ?? [:]
            let metadata = payload["metadata"].flatMap { value in
                try? JSONDecoder().decode(MessageMetadata.self, from: JSONEncoder().encode(value))
            }
            messages.append(HistoryMessage(
                id: MessageID(rawValue: id), body: event.displayBody, agentName: event.actorName,
                direction: event.direction ?? "agent_to_boss", status: "delivered", priority: "normal",
                replyTo: payload["reply_to"]?.stringValue, metadata: metadata,
                createdAt: event.createdAt, sessionId: sessionID
            ))
        }
        return messages
    }
}
