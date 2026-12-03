// Session conversation ordering and consecutive standalone update grouping.
// Exports SessionThreads and Card; depends on HibossKit's shared thread fold.

import Foundation
import HibossKit

struct SessionThreads {
    struct Card: Identifiable, Equatable {
        var threads: [MessageThread]
        var id: MessageID { threads[0].id }
        var entries: [HistoryMessage] = []
    }

    let needsYou: [MessageThread]
    let rows: [Row]
    let latestID: String?
    private let messageIDs: Set<MessageID>

    func historyTarget(_ id: MessageID?) -> MessageID? {
        id.flatMap { messageIDs.contains($0) ? $0 : nil }
    }

    init(messages: [HistoryMessage], notes: [SessionNote] = [], events: [SessionEvent] = [],
         calendar: Calendar = .current, keepsTimedOutTickets: Bool = false,
         isOpen: (MessageID) -> Bool) {
        let threads = MessageThread.fold(messages)
        messageIDs = Set(messages.map(\.id))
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
        let timeline = Self.timeline(threads: threads, pinned: pinned, notes: notes, events: events)
        latestID = timeline.last?.id
        rows = Self.group(timeline, calendar: calendar)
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
        case entry(MessageThread, HistoryMessage)
        case note(SessionNote)
        case asked(MessageThread)
        case activity(SessionTranscriptItem)

        var id: String {
            switch self {
            case let .day(date): return "day-\(date.timeIntervalSince1970)"
            case let .card(card): return "card-\(card.id.rawValue)"
            case let .entry(_, message): return "entry-\(message.id.rawValue)"
            case let .note(note): return "note-\(note.id)"
            case let .asked(thread): return "asked-\(thread.id.rawValue)"
            case let .activity(item): return "activity-\(item.id)"
            }
        }
    }

    private enum Item {
        case root(MessageThread, pinned: Bool)
        case entry(MessageThread, HistoryMessage)
        case note(SessionNote)
        case event(SessionEvent)
    }

    private struct Timestamped {
        let date: Date
        let id: String
        let item: Item
        let sequence: Int?

        init(_ date: Date?, _ id: String, _ item: Item, sequence: Int? = nil) {
            self.date = date ?? .distantPast
            self.id = id
            self.item = item
            self.sequence = sequence
        }

        // A note precedes its quoted reply and a question precedes its answers on a timestamp tie.
        var priority: Int {
            switch item {
            case .note: return 0
            case .root where sequence == nil: return 1
            case .entry where sequence == nil: return 3
            default: return 2
            }
        }
    }

    private static func timeline(threads: [MessageThread], pinned: Set<MessageID>, notes: [SessionNote],
                                 events: [SessionEvent]) -> [Timestamped] {
        var items = notes.map { Timestamped(ISODate.parse($0.createdAt), "note-" + $0.id, .note($0)) }
        let messages = events.filter { $0.kind == "message" }
        let positions = messages.map { ($0.messageId ?? $0.id, $0.sequence) }
        let sequences = Dictionary(positions, uniquingKeysWith: min)
        for thread in threads {
            let root = thread.message
            let id = root.id.rawValue
            items.append(Timestamped(root.createdDate, id, .root(thread, pinned: pinned.contains(root.id)),
                                     sequence: sequences[id]))
            for entry in thread.entries {
                items.append(Timestamped(entry.createdDate, entry.id.rawValue, .entry(thread, entry),
                                         sequence: sequences[entry.id.rawValue]))
            }
        }
        for event in events where event.kind != "message" && event.isKnownKind {
            items.append(Timestamped(ISODate.parse(event.createdAt), "event-" + event.id,
                                     .event(event), sequence: event.sequence))
        }
        let ordered = items.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if let left = $0.sequence, let right = $1.sequence, left != right { return left < right }
            return $0.id < $1.id
        }
        return respectingReplyLinks(ordered)
    }

    // Older history can have second-resolution timestamps and no event sequence.
    private static func respectingReplyLinks(_ ordered: [Timestamped]) -> [Timestamped] {
        let messages = Dictionary(ordered.compactMap { item -> (String, Timestamped)? in
            switch item.item {
            case .entry, .root: return (item.id, item)
            default: return nil
            }
        }, uniquingKeysWith: { first, _ in first })
        var emitted: Set<String> = []
        var result: [Timestamped] = []
        for item in ordered {
            switch item.item {
            case .root, .entry:
                var chain: [Timestamped] = []
                var current = item
                while emitted.insert(current.id).inserted {
                    chain.append(current)
                    guard case let .entry(_, message) = current.item, let parentID = message.replyTo,
                          let parent = messages[parentID], parent.date == current.date else { break }
                    current = parent
                }
                result.append(contentsOf: chain.reversed())
            default: result.append(item)
            }
        }
        return result
    }

    private static func group(_ timeline: [Timestamped], calendar: Calendar) -> [Row] {
        var rows: [Row] = []
        let days = Dictionary(grouping: timeline) { calendar.startOfDay(for: $0.date) }
        for day in days.keys.sorted() {
            rows.append(.day(day))
            var items = (days[day] ?? [])[...]
            while let first = items.popFirst() {
                switch first.item {
                case let .note(note): rows.append(.note(note))
                case let .entry(thread, entry): rows.append(.entry(thread, entry))
                case let .root(thread, true): rows.append(.asked(thread))
                case let .root(thread, false): rows.append(.card(card(starting: thread, remaining: &items)))
                case let .event(event):
                    var run = [event]
                    while case let .event(next)? = items.first?.item {
                        run.append(next)
                        items = items.dropFirst()
                    }
                    rows += SessionTranscriptLayout.items(from: run).map(Row.activity)
                }
            }
        }
        return rows
    }

    private static func card(starting thread: MessageThread,
                             remaining: inout ArraySlice<Timestamped>) -> Card {
        var card = Card(threads: [thread])
        while case let .root(next, false)? = remaining.first?.item,
              let previous = card.threads.last, canMerge(previous, next) {
            card.threads.append(next)
            remaining = remaining.dropFirst()
        }
        while case let .entry(parent, message)? = remaining.first?.item, parent.id == thread.id {
            card.entries.append(message)
            remaining = remaining.dropFirst()
        }
        return card
    }
}
