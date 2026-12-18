// Pure session presentation: pinned decisions, activity ordering, and consecutive updates.
// Exports: SessionThreadLogic, SessionConversationCard, and SessionReactionChip.
// Dependencies: Foundation and HibossKit thread/reaction models; no view state.

import Foundation
import HibossKit

struct SessionConversationCard: Identifiable {
    var threads: [MessageThread]
    var entries: [HistoryMessage] = []
    var isContinuation = false
    var firstMessage: HistoryMessage { isContinuation ? entries[0] : threads[0].message }
    var id: MessageID { firstMessage.id }
}

struct SessionConversationDay: Identifiable {
    let id: Date
    var cards: [SessionConversationCard]
}

struct SessionReactionChip: Equatable {
    let emoji: String
    let count: Int
    var text: String { count > 1 ? "\(emoji) \(count)" : emoji }
    var accessibilityLabel: String { "\(emoji), \(count)" }
}

struct SessionThreadLogic {
    let needsYou: [MessageThread]
    let conversation: [SessionConversationCard]
    private let calendar: Calendar

    init(threads: [MessageThread], answerability: AnswerableDecisions, now: Date,
         calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
        needsYou = threads.filter {
            answerability.state(for: $0.id) == .open && $0.replies.isEmpty
                && $0.message.canAnswerHistory(at: now)
        }.sorted {
            let left = $0.message.expirationDate ?? .distantFuture
            let right = $1.message.expirationDate ?? .distantFuture
            return left == right ? Self.older($0, $1) : left < right
        }
        let pinned = Set(needsYou.map(\.id))
        conversation = Self.cards(threads: threads, pinned: pinned, calendar: calendar)
    }

    /// `cards` grouped by the local day each starts on.
    func days(_ cards: [SessionConversationCard]) -> [SessionConversationDay] {
        var days: [SessionConversationDay] = []
        for card in cards {
            let date = calendar.startOfDay(for: ISODate.parse(card.firstMessage.createdAt) ?? .distantPast)
            if days.last?.id == date {
                days[days.count - 1].cards.append(card)
            } else {
                days.append(SessionConversationDay(id: date, cards: [card]))
            }
        }
        return days
    }

    static func answerability(for thread: MessageThread,
                              from value: AnswerableDecisions) -> AnswerableDecisions {
        guard thread.message.isDecision, !thread.replies.isEmpty else { return value }
        return AnswerableDecisions(isLoaded: value.isLoaded, openIDs: value.openIDs,
            closedIDs: value.closedIDs.union([thread.id]))
    }

    static func reactionChips(_ message: HistoryMessage) -> [SessionReactionChip] {
        (message.metadata?.reactionGroups ?? []).map { SessionReactionChip(emoji: $0.emoji, count: $0.count) }
    }

    static func hasDetails(_ message: HistoryMessage) -> Bool {
        // Body, content and attachments are already rendered inline.
        !(message.metadata?.files.isEmpty ?? true)
    }

    static func dayTitle(_ date: Date, now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return L("Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return L("Yesterday") }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        var style: Date.FormatStyle = sameYear
            ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year()
        style.calendar = calendar
        return date.formatted(style)
    }

    private static func older(_ left: MessageThread, _ right: MessageThread) -> Bool {
        let a = ISODate.parse(left.message.createdAt) ?? .distantPast
        let b = ISODate.parse(right.message.createdAt) ?? .distantPast
        return a == b ? left.id.rawValue < right.id.rawValue : a < b
    }

    static func canMerge(_ left: MessageThread, _ right: MessageThread) -> Bool {
        let a = left.message, b = right.message
        guard a.direction == "agent_to_boss", b.direction == a.direction,
              let agent = a.agentName, !agent.isEmpty, b.agentName == agent,
              !a.isDecision, !b.isDecision, left.entries.isEmpty, right.entries.isEmpty,
              let start = ISODate.parse(a.createdAt), let end = ISODate.parse(b.createdAt) else {
            return false
        }
        return end.timeIntervalSince(start) <= 600
    }
}
