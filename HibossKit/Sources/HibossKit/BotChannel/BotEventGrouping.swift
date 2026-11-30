// Pure grouping for the bot-channel list: ×N fold groups, consecutive-fills groups, day sections,
// filter counts. Exports BotFilter, BotFoldGroup, BotFillsGroup, BotChannelItem, BotDaySection,
// BotFilterCounts and BotEventGrouping. A group's id is its oldest member's message id.
// Dependencies: Foundation Calendar and BotEvent.

import Foundation

public enum BotFilter: String, CaseIterable, Sendable {
    case all, alerts, fills, status

    public func includes(_ kind: BotEventKind) -> Bool {
        switch self {
        case .all: true
        case .alerts: kind == .alert
        case .fills: kind == .fill
        case .status: kind == .status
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

/// Consecutive fill messages on one day, shown as "3 orders filled" with one line per fill.
public struct BotFillsGroup: Identifiable, Equatable, Sendable {
    public let id: MessageID
    /// Newest first; never empty.
    public let events: [BotEvent]

    public init(id: MessageID, events: [BotEvent]) {
        precondition(!events.isEmpty)
        self.id = id
        self.events = events
    }

    public var fills: [BotFill] { events.flatMap(\.fills) }
    /// The sum of the priced fills, in ten-thousandths of a dollar.
    public var netUnits: Int64 { fills.compactMap(\.netUnits).reduce(0, +) }
    public var unpriced: Int { fills.filter { $0.netUnits == nil }.count }
    public var latestTime: Date { events[0].time }
    public var oldestTime: Date { events[events.count - 1].time }
}

public enum BotChannelItem: Identifiable, Equatable, Sendable {
    case event(BotFoldGroup)
    case fills(BotFillsGroup)

    public var id: MessageID {
        switch self {
        case let .event(group): group.id
        case let .fills(group): group.id
        }
    }

    public var kind: BotEventKind {
        switch self {
        case let .event(group): group.latest.kind
        case .fills: .fill
        }
    }

    public var events: [BotEvent] {
        switch self {
        case let .event(group): group.events
        case let .fills(group): group.events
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
    public var alerts = 0
    public var fills = 0
    public var status = 0

    public init(alerts: Int = 0, fills: Int = 0, status: Int = 0) {
        self.alerts = alerts
        self.fills = fills
        self.status = status
    }

    public var all: Int { alerts + fills + status }
    /// How many of alerts, fills and status have at least one event.
    public var categories: Int { [alerts, fills, status].filter { $0 > 0 }.count }

    public subscript(filter: BotFilter) -> Int {
        switch filter {
        case .all: all
        case .alerts: alerts
        case .fills: fills
        case .status: status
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
    public static func items(_ events: [BotEvent], calendar: Calendar = .current) -> [BotChannelItem] {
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
            return run[0].kind == .fill ? .fills(BotFillsGroup(id: id, events: run))
                : .event(BotFoldGroup(id: id, events: run))
        }
    }

    /// `newer` is directly above `older` in the list.
    static func belongTogether(_ newer: BotEvent, _ older: BotEvent, calendar: Calendar) -> Bool {
        if newer.kind == .fill || older.kind == .fill {
            return newer.kind == older.kind && calendar.isDate(newer.time, inSameDayAs: older.time)
        }
        return newer.foldKey == older.foldKey && newer.time.timeIntervalSince(older.time) < foldWindow
    }

    /// Day sections, newest day first; a row sits under the day of its latest event.
    public static func sections(_ items: [BotChannelItem], filter: BotFilter = .all,
                                calendar: Calendar = .current) -> [BotDaySection] {
        var sections: [BotDaySection] = []
        for item in items where filter.includes(item.kind) {
            let day = calendar.startOfDay(for: item.latestTime)
            if let last = sections.last, last.day == day {
                sections[sections.count - 1] = BotDaySection(day: day, items: last.items + [item])
            } else {
                sections.append(BotDaySection(day: day, items: [item]))
            }
        }
        return sections
    }

    /// Counts loaded events (messages), not rows.
    public static func counts(_ events: [BotEvent]) -> BotFilterCounts {
        var counts = BotFilterCounts()
        for event in events {
            switch event.kind {
            case .alert: counts.alerts += 1
            case .fill: counts.fills += 1
            case .status: counts.status += 1
            }
        }
        return counts
    }
}
