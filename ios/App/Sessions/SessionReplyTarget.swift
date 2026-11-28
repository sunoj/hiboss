// Candidate projection and draft state shared by the session composer and its tests.
// Dependencies: HibossKit history and live transcript models, and InboxStore answerability.

import Foundation
import HibossKit

struct SessionReplyTarget: Equatable, Identifiable {
    let id: MessageID
    let sequence: Int
    let text: String
    let isDecision: Bool

    var label: String {
        isDecision ? String(localized: "Custom answer to: \(text)")
            : String(localized: "Replying to: \(text)")
    }

    @MainActor
    /// The composer's target. A pinned draft or the boss's explicit choice holds even when that
    /// decision closes: the target is then nil (controls disabled) rather than silently another one.
    static func resolve(targets: [SessionReplyTarget], pinned: MessageID?, selected: MessageID?,
                        primary: MessageID?, direct: Bool) -> SessionReplyTarget? {
        if let chosen = pinned ?? selected { return targets.first { $0.id == chosen } }
        return targets.first(where: { $0.id == primary })
            ?? targets.last(where: { $0.isDecision })
            ?? (direct ? targets.last : nil)
    }

    static func eligible(events: [SessionEvent], store: InboxStore,
                         messages: [HistoryMessage] = []) -> [Self] {
        guard store.requiredInputLoaded else { return [] }
        var seen: Set<MessageID> = []
        let live: [Self] = events.sorted { $0.sequence > $1.sequence }.compactMap { event in
            guard event.kind == "message", event.direction == "agent_to_boss",
                  let raw = event.messageId else { return nil }
            let id = MessageID(rawValue: raw)
            let message = store.requiredInputs.first { $0.id == id } ?? store.message(for: id)
                ?? historyMessage(for: event, id: id)
            let answerability = store.answerability(for: id)
            let decision = message.isDecision
            if decision && answerability != .open { return nil }
            guard seen.insert(id).inserted else { return nil }
            let body = message.body
            let text = decision ? body : String(body.split(separator: "\n", omittingEmptySubsequences: false)
                .first ?? "")
            return Self(id: id, sequence: event.sequence, text: text, isDecision: decision)
        }
        let snapshot = messages.filter {
            $0.isDecision && store.answerability(for: $0.id) == .open && seen.insert($0.id).inserted
        }
            .map { Self(id: $0.id, sequence: 0, text: $0.body, isDecision: true) }
        return (snapshot + live).sorted { $0.sequence < $1.sequence }
    }

    private static func historyMessage(for event: SessionEvent, id: MessageID) -> HistoryMessage {
        let payload = event.payload?.objectValue
        let options: [String]
        if case let .array(values)? = payload?["options"] { options = values.compactMap(\.stringValue) }
        else { options = [] }
        return HistoryMessage(
            id: id, body: event.displayBody, direction: event.direction ?? "agent_to_boss",
            status: "delivered", priority: "normal", mode: payload?["mode"]?.stringValue,
            type: payload?["type"]?.stringValue, metadata: MessageMetadata(options: options),
            createdAt: event.createdAt
        )
    }
}

struct SessionReplyDraft {
    private(set) var text = ""
    private(set) var pinned: SessionReplyTarget?

    func target(in targets: [SessionReplyTarget]) -> SessionReplyTarget? {
        guard let pinned else { return targets.last }
        return targets.contains { $0.id == pinned.id } ? pinned : nil
    }

    func newer(in targets: [SessionReplyTarget]) -> SessionReplyTarget? {
        guard let pinned, let newest = targets.last,
              newest.id != pinned.id, newest.sequence > pinned.sequence else { return nil }
        return newest
    }

    mutating func update(_ text: String, targets: [SessionReplyTarget]) {
        if self.text.isEmpty && !text.isEmpty { pinned = targets.last }
        self.text = text
        if text.isEmpty { pinned = nil }
    }

    mutating func select(_ target: SessionReplyTarget) {
        pinned = text.isEmpty ? nil : target
    }
}
