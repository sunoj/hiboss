// Formats the observation retained by a panel and its lifecycle ending.
// Relative durations can use the same server clock as freshness decisions.

import SwiftUI

public enum PanelFreshnessPhrase: Equatable {
    case waitingForFirstUpdate(published: Date?)
    case updated(Date)
    case quiet(since: Date)
    case asOf(Date)
    case paused(Date?)
    case ended(PanelTaskState, Date?)

    public var title: String { text() }

    public func text(at now: Date = .now, lostReason: String? = nil) -> String {
        func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        func age(_ date: Date) -> String {
            Duration.seconds(max(0, now.timeIntervalSince(date))).formatted(
                .units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 1))
        }
        switch self {
        case .waitingForFirstUpdate: return kitL("Waiting for the first update")
        case let .updated(date): return kitL("Updated \(age(date)) ago")
        case let .quiet(date): return kitL("No update for \(age(date))")
        case let .asOf(date): return kitL("as of \(time(date))")
        case let .paused(date): return date.map { kitL("Paused \(time($0))") } ?? kitL("Paused")
        case let .ended(state, date):
            guard let date else { return state.title }
            let stamp = Calendar.current.isDate(date, inSameDayAs: now) ? time(date)
                : date.formatted(date: .abbreviated, time: .shortened)
            if state == .lost && lostReason == "session_ended" {
                return kitL("Lost contact · session ended \(stamp)")
            }
            if state == .lost && lostReason == "no_contact" {
                return kitL("Lost contact · no update since \(stamp)")
            }
            return kitL("\(state.title) · \(stamp)")
        }
    }

    public var symbol: String {
        switch self {
        case .waitingForFirstUpdate: "hourglass"
        case .updated: PanelTaskState.running.symbol
        case .quiet: "clock.badge.exclamationmark"
        case .asOf: "wifi.slash"
        case .paused: PanelTaskState.paused.symbol
        case let .ended(state, _): state.symbol
        }
    }

    public var color: Color {
        switch self {
        case .quiet, .ended(.lost, _): .orange
        case .updated, .ended(.completed, _): .green
        case .ended(.failed, _): .red
        default: .secondary
        }
    }
}
