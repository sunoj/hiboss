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
            let dated = ([thread.message] + thread.entries).map {
                (message: $0, date: ISODate.parse($0.createdAt) ?? .distantPast)
            }
            let links = Dictionary(dated.map {
                ($0.message.id.rawValue, Link(date: $0.date, parent: $0.message.replyTo))
            }, uniquingKeysWith: { first, _ in first })
            var lengths: [String: Int] = [:]
            return dated.map { message, date in
                let depth = ancestorCount(message.replyTo, at: date, links: links, lengths: &lengths)
                return Item(thread: thread, message: message, date: date, depth: depth)
            }
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.depth != $1.depth { return $0.depth < $1.depth }
            return $0.message.id.rawValue < $1.message.id.rawValue
        }
    }

    private struct Link {
        let date: Date
        let parent: String?
    }

    // Count distinct same-time ancestors, including each member of a malformed cycle once.
    private static func ancestorCount(_ parent: String?, at date: Date, links: [String: Link],
                                      lengths: inout [String: Int]) -> Int {
        guard let parent, links[parent]?.date == date else { return 0 }
        if let known = lengths[parent] { return known }
        var path: [String] = []
        var indices: [String: Int] = [:]
        var next: String? = parent
        var count = 0
        while let id = next, let link = links[id], link.date == date {
            if let known = lengths[id] {
                count = known
                break
            }
            if let start = indices[id] {
                count = path.count - start
                for member in path[start...] { lengths[member] = count }
                path.removeSubrange(start...)
                break
            }
            indices[id] = path.count
            path.append(id)
            next = link.parent
        }
        for member in path.reversed() {
            count += 1
            lengths[member] = count
        }
        return count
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
