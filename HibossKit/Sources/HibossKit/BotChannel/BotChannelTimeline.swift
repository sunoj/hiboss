// The bot-channel list model a screen keeps for its lifetime: loaded events, rows, filter counts
// and the filter-visibility latch. Exports BotChannelTimeline.
// Row ids stay put as pages load: a row keeps the id it was first given while any member remains.
// Records count as records only while their template is active (in the loaded charts); once the
// templates are known, records of any other template read as status rows.
// Dependencies: BotEvent, BotEventGrouping and BotRecordTemplate.

import Foundation

public struct BotChannelTimeline: Sendable {
    /// Loaded events, newest first, one per message.
    public private(set) var events: [BotEvent] = []
    /// Rows in list order (newest first) before filtering.
    public private(set) var items: [BotChannelItem] = []
    public private(set) var counts = BotFilterCounts()
    /// True once the loaded events span two or more of alerts, status and templates; never false again.
    public private(set) var showsFilter = false
    /// The active templates in chart order; nil until the charts have loaded.
    public private(set) var templates: [BotRecordTemplate]?
    public let calendar: Calendar
    private var loaded: [BotEvent] = []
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
        loaded = Array(unique.values)
        rebuild()
    }

    /// Sets the channel's active templates (from its charts); unchanged templates rebuild nothing.
    public mutating func update(templates: [BotRecordTemplate]) {
        guard templates != self.templates else { return }
        self.templates = templates
        rebuild()
    }

    private mutating func rebuild() {
        let active = templates.map { Set($0.map(\.id)) }
        let resolved = loaded.map { event -> BotEvent in
            guard event.kind == .record, let active else { return event }
            return event.templateID.map { active.contains($0) } == true ? event : event.asStatus()
        }
        events = BotEventGrouping.sorted(resolved)
        let byID = Dictionary((templates ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        items = anchored(BotEventGrouping.items(events, templates: byID, calendar: calendar))
        counts = BotEventGrouping.counts(events)
        if counts.categories >= 2 { showsFilter = true }
    }

    /// The filter counts with the boss's handled alerts taken out of the Alerts segment.
    public func counts(isHandled: (BotEvent) -> Bool) -> BotFilterCounts {
        BotEventGrouping.counts(events, isHandled: isHandled)
    }

    /// Whether any loaded message carries a record stamp, active template or not.
    public var hasStampedRecords: Bool { loaded.contains { $0.kind == .record } }

    /// All · one per active template that has a card or loaded records · Alerts · Status.
    public func filters(charts: [RecordChart]) -> [BotFilter] {
        let visible = Set(charts.filter(\.showsCard).map(\.templateID))
        let shown = (templates ?? []).filter { visible.contains($0.id) || counts.records[$0.id] != nil }
        return [.all] + shown.map { .records(templateID: $0.id) } + [.alerts, .status]
    }

    /// A records segment's name: its template's name.
    public func name(of templateID: String) -> String? {
        templates?.first { $0.id == templateID }?.name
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
            case let .records(group):
                return .records(BotRecordsGroup(id: id, templateID: group.templateID, events: group.events,
                                                template: group.template))
            }
        }
        anchors = next
        return result
    }
}
