// Session conversation ordering and consecutive standalone update grouping.
// Exports SessionThreads and Card; depends on HibossKit's shared thread fold.

import Foundation
import HibossKit

struct SessionThreads {
    struct Card: Identifiable, Equatable {
        var threads: [MessageThread]
        var id: MessageID { threads[0].id }
        var lastActivity: Date { threads.map(SessionThreads.lastActivity).max() ?? .distantPast }
    }

    let needsYou: [MessageThread]
    let conversation: [Card]

    func historyTarget(_ id: MessageID?) -> MessageID? {
        guard let id else { return nil }
        let appears = conversation.contains { card in
            card.threads.contains { thread in thread.id == id || thread.entries.contains { $0.id == id } }
        }
        return appears ? id : nil
    }

    init(messages: [HistoryMessage], keepsTimedOutTickets: Bool = false, isOpen: (MessageID) -> Bool) {
        let threads = MessageThread.fold(messages).sorted {
            let left = $0.message.createdDate ?? .distantPast
            let right = $1.message.createdDate ?? .distantPast
            return left == right ? $0.id.rawValue < $1.id.rawValue : left < right
        }
        // A retained server input can display its expired ticket while the next snapshot is pending.
        let ticketTime: Date = keepsTimedOutTickets ? .distantPast : .now
        needsYou = threads.filter {
            $0.message.isDecision && !$0.message.hasClosedDecisionStatus && $0.replies.isEmpty
                && ($0.outcome(at: ticketTime) == .open || $0.message.options.isEmpty) && isOpen($0.id)
        }.sorted {
            let left = $0.message.expirationDate ?? .distantFuture
            let right = $1.message.expirationDate ?? .distantFuture
            if left != right { return left < right }
            let first = $0.message.createdDate ?? .distantPast
            let second = $1.message.createdDate ?? .distantPast
            return first == second ? $0.id.rawValue < $1.id.rawValue : first < second
        }
        let pinned = Set(needsYou.map(\.id))
        var cards: [Card] = []
        // Pinned decisions still break consecutive runs of standalone updates.
        for thread in threads {
            if !pinned.contains(thread.id), let previous = cards.last?.threads.last,
               Self.canMerge(previous, thread), let index = cards.indices.last {
                cards[index].threads.append(thread)
            } else {
                cards.append(Card(threads: [thread]))
            }
        }
        conversation = cards.filter { !pinned.contains($0.id) }.sorted {
            $0.lastActivity == $1.lastActivity
                ? $0.id.rawValue < $1.id.rawValue : $0.lastActivity > $1.lastActivity
        }
    }

    static func lastActivity(_ thread: MessageThread) -> Date {
        ([thread.message] + thread.entries).flatMap { message in
            [message.createdDate ?? .distantPast]
                + (message.metadata?.reactions.compactMap { $0.createdAt.flatMap(ISODate.parse) } ?? [])
        }.max() ?? .distantPast
    }

    static func hasDetails(_ message: HistoryMessage) -> Bool {
        let content = message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (!content.isEmpty && content != message.body.trimmingCharacters(in: .whitespacesAndNewlines))
            || !(message.metadata?.files.isEmpty ?? true)
    }

    private static func canMerge(_ first: MessageThread, _ next: MessageThread) -> Bool {
        guard !first.isBoss, !next.isBoss, first.entries.isEmpty, next.entries.isEmpty,
              first.message.options.isEmpty, next.message.options.isEmpty,
              !first.message.isDecision, !next.message.isDecision,
              let agent = first.message.agentName, agent == next.message.agentName,
              let start = first.message.createdDate, let end = next.message.createdDate else { return false }
        return end.timeIntervalSince(start) <= 600
    }
}

extension SessionThreads {
    enum Row: Identifiable {
        case day(Date)
        case card(Card)
        case note(SessionNote)
        /// Where a pinned decision was asked: a one-line pointer to the pinned card.
        case asked(MessageThread)

        var id: String {
            switch self {
            case let .day(date): return "day-\(date.timeIntervalSince1970)"
            case let .card(card): return "card-\(card.id.rawValue)"
            case let .note(note): return "note-\(note.id)"
            case let .asked(thread): return "asked-\(thread.id.rawValue)"
            }
        }
    }

    func rows(notes: [SessionNote], calendar: Calendar = .current) -> [Row] {
        let entries: [(date: Date, row: Row)] = conversation.map { ($0.lastActivity, .card($0)) }
            + notes.map { (ISODate.parse($0.createdAt) ?? .distantPast, .note($0)) }
            + needsYou.map { ($0.message.createdDate ?? .distantPast, .asked($0)) }
        let days = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return days.keys.sorted(by: >).flatMap { day in
            let ordered = (days[day] ?? []).sorted {
                $0.date == $1.date ? $0.row.id < $1.row.id : $0.date > $1.date
            }
            return [Row.day(day)] + ordered.map(\.row)
        }
    }
}
