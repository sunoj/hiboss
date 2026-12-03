// Places individual thread members at their send time before merging adjacent messages.
// Preserves reply ancestry on timestamp ties and separates conversation days.

import Foundation
import HibossKit

extension SessionThreadLogic {
    private struct Item {
        let thread: MessageThread
        let message: HistoryMessage
        let date: Date
        let depth: Int
        var isRoot: Bool { message.id == thread.id }
    }

    private static func timeline(_ threads: [MessageThread]) -> [Item] {
        threads.flatMap { thread in
            let members = [thread.message] + thread.entries
            let byID = Dictionary(members.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
            return members.map { message in
                let date = ISODate.parse(message.createdAt) ?? .distantPast
                var parentID = message.replyTo
                var seen: Set<String> = []
                while let id = parentID, let parent = byID[id], (ISODate.parse(parent.createdAt) ?? .distantPast) == date,
                      seen.insert(id).inserted {
                    parentID = parent.replyTo
                }
                return Item(thread: thread, message: message, date: date, depth: seen.count)
            }
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.depth != $1.depth { return $0.depth < $1.depth }
            return $0.message.id.rawValue < $1.message.id.rawValue
        }
    }

    static func cards(threads: [MessageThread], pinned: Set<MessageID>,
                      calendar: Calendar) -> [SessionConversationCard] {
        var cards: [SessionConversationCard] = []
        var previous: Item?
        for item in timeline(threads) {
            defer { previous = item }
            if item.isRoot && pinned.contains(item.thread.id) { continue }
            if let previous, !cards.isEmpty, !pinned.contains(previous.message.id),
               calendar.isDate(previous.date, inSameDayAs: item.date) {
                if !item.isRoot && previous.thread.id == item.thread.id {
                    cards[cards.count - 1].entries.append(item.message)
                    continue
                }
                if previous.isRoot && item.isRoot && canMerge(previous.thread, item.thread) {
                    cards[cards.count - 1].threads.append(item.thread)
                    continue
                }
            }
            cards.append(SessionConversationCard(threads: [item.thread],
                entries: item.isRoot ? [] : [item.message], isContinuation: !item.isRoot))
        }
        return cards
    }
}
