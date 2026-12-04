// Pure grouping for the bot-channel list: ×N fold groups, consecutive-records groups (one template,
// one day), day sections, filter counts. Exports BotFilter, BotFoldGroup, BotRecordsGroup,
// BotChannelItem, BotDaySection, BotFilterCounts and BotEventGrouping. A group's id is its oldest
// member's message id. Dependencies: Foundation Calendar, BotEvent, BotRecordTemplate.

import Foundation

/// All · one segment per active template · Alerts · Status. Stored per channel by `rawValue`.
public enum BotFilter: Hashable, Sendable {
    case all, alerts, status
    case records(templateID: String)

    public init?(rawValue: String) {
        switch rawValue {
        case "all": self = .all
        case "alerts": self = .alerts
        case "status": self = .status
        default:
            guard rawValue.hasPrefix("records:"), rawValue.count > 8 else { return nil }
            self = .records(templateID: String(rawValue.dropFirst(8)))
        }
    }

    public var rawValue: String {
        switch self {
        case .all: "all"
        case .alerts: "alerts"
        case .status: "status"
        case let .records(templateID): "records:\(templateID)"
        }
    }

    /// The template a records segment shows; nil for All, Alerts and Status.
    public var templateID: String? {
        if case let .records(templateID) = self { return templateID }
        return nil
    }

    public func includes(_ item: BotChannelItem) -> Bool {
        switch self {
        case .all: true
        case .alerts: item.kind == .alert
        case .status: item.kind == .status
        case let .records(templateID): item.templateID == templateID
        }
    }
}

/// Consecutive events with the same fold key, each less than 2 hours after the one before.
public struct BotFoldGroup: Identifiable, Equatable, Sendable {
    public let id: MessageID
    /// Newest first; never empty.
    public let events: [BotEvent]

    public init(id: MessageID, events: [BotEvent]) {
        precondition(!events.isEmpty)
        self.id = id
        self.events = events
    }

    /// The row shows the latest event's values (such as the current balance).
    public var latest: BotEvent { events[0] }
    public var oldest: BotEvent { events[events.count - 1] }
    public var count: Int { events.count }
    public var timeSpan: ClosedRange<Date> { oldest.time...latest.time }
}

/// Consecutive records of one template on one day, shown as "3 × Deploys" with one line per record.
public struct BotRecordsGroup: Identifiable, Equatable, Sendable {
    public let id: MessageID
    public let templateID: String
    /// Newest first; never empty.
    public let events: [BotEvent]
    /// The template's chart entry; nil until the charts load.
    public let template: BotRecordTemplate?

    public init(id: MessageID, templateID: String, events: [BotEvent], template: BotRecordTemplate? = nil) {
        precondition(!events.isEmpty)
        self.id = id
        self.templateID = templateID
        self.events = events
        self.template = template
    }

    /// This template's records, newest message first.
    public var records: [BotRecord] { events.flatMap(\.records).filter { $0.templateID == templateID } }
    /// The template name, else the latest message's title.
    public var name: String { template?.name ?? events[0].title }
    /// The sum of the records' amounts; nil when the template only counts or none has an amount.
    public var totalUnits: Int64? {
        guard template?.hasValue != false else { return nil }
        let amounts = records.compactMap(\.units)
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }
    public var latestTime: Date { events[0].time }

    /// The message a record came from.
    public func event(for record: BotRecord) -> BotEvent? { events.first { $0.id == record.messageID } }

    /// The full embed behind a record line: every field, the description, footer and time.
    public func card(for record: BotRecord) -> MessageEmbed? {
        event(for: record).flatMap { BotRecord.card(record.embed, in: $0.cards) }
    }
}

public enum BotChannelItem: Identifiable, Equatable, Sendable {
    case event(BotFoldGroup)
    case records(BotRecordsGroup)

    public var id: MessageID {
        switch self {
        case let .event(group): group.id
        case let .records(group): group.id
        }
    }

    public var kind: BotEventKind {
        switch self {
        case let .event(group): group.latest.kind
        case .records: .record
        }
    }

    public var templateID: String? {
        if case let .records(group) = self { return group.templateID }
        return nil
    }

    public var events: [BotEvent] {
        switch self {
        case let .event(group): group.events
        case let .records(group): group.events
        }
    }

    public var latestTime: Date { events[0].time }
}

public struct BotDaySection: Identifiable, Equatable, Sendable {
    /// Start of the day in the grouping calendar.
    public let day: Date
    public let items: [BotChannelItem]
    public var id: Date { day }
}

public struct BotFilterCounts: Equatable, Sendable {
    /// Unhandled alerts: the Alerts segment's count.
    public var alerts = 0
    public var status = 0
    /// Events per template id.
    public var records: [String: Int] = [:]
    /// Alerts the boss marked handled; All still counts them.
    public var handledAlerts = 0

    public init(alerts: Int = 0, status: Int = 0, records: [String: Int] = [:], handledAlerts: Int = 0) {
        self.alerts = alerts
        self.status = status
        self.records = records
        self.handledAlerts = handledAlerts
    }

    public var all: Int { alerts + handledAlerts + status + records.values.reduce(0, +) }
    /// How many of alerts, status and each template have at least one event.
    public var categories: Int {
        ([alerts + handledAlerts, status] + Array(records.values)).filter { $0 > 0 }.count
    }

    public subscript(filter: BotFilter) -> Int {
        switch filter {
        case .all: all
        case .alerts: alerts
        case .status: status
        case let .records(templateID): records[templateID] ?? 0
        }
    }
}

public enum BotEventGrouping {
    /// Repeats fold only while each is less than this after the previous one.
    public static let foldWindow: TimeInterval = 2 * 60 * 60

    /// Newest first; equal times order by message id, newest id first, so the order is total.
    public static func sorted(_ events: [BotEvent]) -> [BotEvent] {
        events.sorted { $0.time != $1.time ? $0.time > $1.time : $0.id.rawValue > $1.id.rawValue }
    }

    /// Groups newest-first events into rows. Each row's id is its oldest member's id.
    public static func items(_ events: [BotEvent], templates: [String: BotRecordTemplate] = [:],
                             calendar: Calendar = .current) -> [BotChannelItem] {
        var runs: [[BotEvent]] = []
        for event in events {
            if let previous = runs.last?.last, belongTogether(previous, event, calendar: calendar) {
                runs[runs.count - 1].append(event)
            } else {
                runs.append([event])
            }
        }
        return runs.map { run in
            let id = run[run.count - 1].id
            guard run[0].kind == .record, let templateID = run[0].templateID else {
                return .event(BotFoldGroup(id: id, events: run))
            }
            return .records(BotRecordsGroup(id: id, templateID: templateID, events: run,
                                            template: templates[templateID]))
        }
    }

    /// `newer` is directly above `older` in the list.
    static func belongTogether(_ newer: BotEvent, _ older: BotEvent, calendar: Calendar) -> Bool {
        if newer.kind == .record || older.kind == .record {
            return newer.kind == older.kind && newer.templateID == older.templateID
                && calendar.isDate(newer.time, inSameDayAs: older.time)
        }
        return newer.foldKey == older.foldKey && newer.time.timeIntervalSince(older.time) < foldWindow
    }

    /// Day sections, newest day first; a row sits under the day of its latest event.
    public static func sections(_ items: [BotChannelItem], filter: BotFilter = .all,
                                calendar: Calendar = .current) -> [BotDaySection] {
        var sections: [BotDaySection] = []
        for item in items where filter.includes(item) {
            let day = calendar.startOfDay(for: item.latestTime)
            if let last = sections.last, last.day == day {
                sections[sections.count - 1] = BotDaySection(day: day, items: last.items + [item])
            } else {
                sections.append(BotDaySection(day: day, items: [item]))
            }
        }
        return sections
    }

    /// Counts loaded events (messages), not rows; handled alerts count apart from the Alerts segment.
    public static func counts(_ events: [BotEvent], isHandled: (BotEvent) -> Bool = { _ in false }) -> BotFilterCounts {
        var counts = BotFilterCounts()
        for event in events {
            switch event.kind {
            case .alert where isHandled(event): counts.handledAlerts += 1
            case .alert: counts.alerts += 1
            case .record: counts.records[event.templateID ?? "", default: 0] += 1
            case .status: counts.status += 1
            }
        }
        return counts
    }
}
