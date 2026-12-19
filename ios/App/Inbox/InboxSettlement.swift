// Settled-decision lookup: keep an answered card visible and join session replies.
// Exports: DecisionSettlement and InboxStore helpers for cards / threads.
// Dependencies: SwiftUI Text, HibossKit HistoryMessage, SessionGrouping, AnswerAttribution.

import HibossKit
import SwiftUI

/// The recorded choice for a decision, plus which surface produced it.
struct DecisionSettlement: Equatable {
    let answer: String
    let source: String?
    /// The server's timeout default, from the reply's `auto_default` marker, never from `source`.
    var isAutoDefault = false
    var answeredBy: AnsweringDevice? = nil

    var dismissed: DismissReason? = nil

    var sourceLabel: String? { answeredBy?.displayLabel ?? source.map(AnswerSource.label) }

    /// True when the answer came from another boss surface, not this iOS client.
    var answeredElsewhere: Bool {
        guard let source, !isAutoDefault else { return false }
        return source.lowercased() != "ios"
    }

    /// Who produced the answer. A timeout default is never worded as the boss's answer.
    var attribution: Text { Text(verbatim: attributionText) }

    var attributionText: String {
        if dismissed != nil { return sourceLabel ?? "" }
        let shown = answeredBy != nil || answeredElsewhere ? sourceLabel : nil
        return AnswerAttribution.text(isAutoDefault: isAutoDefault, sourceLabel: shown)
    }

    /// The pending card's auto-select glyph, not the checkmark of a choice someone made.
    var symbol: String {
        if dismissed != nil { return "xmark.circle" }
        return isAutoDefault ? "clock.arrow.circlepath" : "checkmark.circle.fill"
    }
}

extension DecisionSettlement {
    /// The persisted reply's answer, source and automatic marker; nil for an empty reply.
    init?(reply: HistoryMessage) {
        self.init(outcome: ThreadOutcome(reply: reply), source: reply.metadata?.source,
                  answeredBy: reply.metadata?.answeredBy)
    }

    private init?(outcome: ThreadOutcome, source: String?, answeredBy: AnsweringDevice? = nil) {
        switch outcome {
        case let .chosen(answer, replySource), let .replied(answer, replySource):
            guard !answer.isEmpty else { return nil }
            self.init(answer: answer, source: replySource, answeredBy: answeredBy)
        case let .autoSelected(answer):
            guard let answer, !answer.isEmpty else { return nil }
            self.init(answer: answer, source: source, isAutoDefault: true)
        case let .dismissed(reason, replySource):
            self.init(answer: reason.outcomeTitle, source: replySource, answeredBy: answeredBy,
                      dismissed: reason)
        case .open, .expired, .none:
            return nil
        }
    }

    /// A live stream resolution, until the persisted reply arrives with history.
    init?(resolution: OptionResolution) {
        guard let text = resolution.answer?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        // The stream carries only the canonical body. History replaces this with the typed marker.
        if let reason = DismissReason.allCases.first(where: { $0.replyBody == text }) {
            self.init(answer: reason.outcomeTitle, source: resolution.source,
                      answeredBy: resolution.answeredBy, dismissed: reason)
            return
        }
        self.init(answer: text, source: resolution.source, isAutoDefault: resolution.isAutoDefault,
                  answeredBy: resolution.answeredBy)
    }

    static func fromReply(in history: [HistoryMessage], for id: MessageID) -> DecisionSettlement? {
        guard let thread = MessageThread.fold(history).first(where: { $0.id == id }),
              let reply = thread.newestReply else { return nil }
        let outcome = thread.message.options.isEmpty ? ThreadOutcome(reply: reply) : thread.outcome
        return DecisionSettlement(outcome: outcome, source: reply.metadata?.source,
                                  answeredBy: reply.metadata?.answeredBy)
    }
}

extension InboxStore {
    /// Answered decision cards kept in the queue so the choice stays visible.
    var settledCards: [HistoryMessage] {
        let live = Set(pending.map(\.id))
        return history
            .filter { message in
                guard !live.contains(message.id) else { return false }
                if settledIDs.contains(message.id) { return true }
                return message.isDecision && !message.isPendingDecision
            }
            .sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
    }

    /// Chosen answer for a decision: local/stream first, then the persisted reply.
    func settlement(for id: MessageID) -> DecisionSettlement? {
        if let local = localResolutions[id] { return local }
        if let reason = message(for: id)?.metadata?.dismissed {
            return DecisionSettlement(answer: reason.outcomeTitle, source: nil, dismissed: reason)
        }
        return DecisionSettlement.fromReply(in: history, for: id)
    }

    /// Session thread: messages keyed to the session, plus replies whose parent is.
    func messages(inSession routeID: String) -> [HistoryMessage] {
        let primary = history.filter { SessionGrouping.sessionKey(for: $0) == routeID }
        let ids = Set(primary.map(\.id.rawValue))
        let extras = history.filter { message in
            guard let parent = message.replyTo, ids.contains(parent) else { return false }
            return SessionGrouping.sessionKey(for: message) != routeID
        }
        return (primary + extras).sorted {
            ($0.createdDate ?? .distantPast) < ($1.createdDate ?? .distantPast)
        }
    }
}
