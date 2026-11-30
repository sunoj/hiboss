// The bot-channel list model a screen keeps for its lifetime: loaded events, rows, filter counts
// and the filter-visibility latch. Exports BotChannelTimeline.
// Row ids stay put as pages load: a row keeps the id it was first given while any member remains.
// Dependencies: BotEvent and BotEventGrouping.

import Foundation

public struct BotChannelTimeline: Sendable {
    /// Loaded events, newest first, one per message.
    public private(set) var events: [BotEvent] = []
    /// Rows in list order (newest first) before filtering.
    public private(set) var items: [BotChannelItem] = []
    public private(set) var counts = BotFilterCounts()
    /// True once the loaded events span two or more of alerts, fills and status; never false again.
    public private(set) var showsFilter = false
    public let calendar: Calendar
    private var anchors: [MessageID: MessageID] = [:]
    private var parsed: [MessageID: (message: HistoryMessage, event: BotEvent)] = [:]

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Replaces the loaded messages (all pages plus live ones). Boss-sent messages are ignored;
    /// unchanged messages are not parsed again.
    public mutating func update(messages: [HistoryMessage]) {
        var next: [MessageID: (message: HistoryMessage, event: BotEvent)] = [:]
        for message in messages where message.direction != "boss_to_agent" {
            if let cached = parsed[message.id], cached.message == message {
                next[message.id] = cached
            } else {
                next[message.id] = (message, BotEvent(message: message))
            }
        }
        parsed = next
        update(events: next.values.map(\.event))
    }

    /// Replaces the loaded events; order does not matter.
    public mutating func update(events: [BotEvent]) {
        var unique: [MessageID: BotEvent] = [:]
        for event in events { unique[event.id] = event }
        self.events = BotEventGrouping.sorted(Array(unique.values))
        items = anchored(BotEventGrouping.items(self.events, calendar: calendar))
        counts = BotEventGrouping.counts(self.events)
        if counts.categories >= 2 { showsFilter = true }
    }

    public func sections(filter: BotFilter = .all) -> [BotDaySection] {
        BotEventGrouping.sections(items, filter: filter, calendar: calendar)
    }

    /// Keeps a row's earlier id when an older page extends it at the bottom; a new row takes
    /// its oldest member's id. An id is always one of the row's own members, so ids stay unique.
    private mutating func anchored(_ fresh: [BotChannelItem]) -> [BotChannelItem] {
        var next: [MessageID: MessageID] = [:]
        let previousAnchors = anchors
        let result = fresh.map { item -> BotChannelItem in
            let members = Set(item.events.map(\.id))
            let previous = item.events.compactMap { previousAnchors[$0.id] }.first { members.contains($0) }
            let id = previous ?? item.id
            for event in item.events { next[event.id] = id }
            switch item {
            case let .event(group): return .event(BotFoldGroup(id: id, events: group.events))
            case let .fills(group): return .fills(BotFillsGroup(id: id, events: group.events))
            }
        }
        anchors = next
        return result
    }
}
