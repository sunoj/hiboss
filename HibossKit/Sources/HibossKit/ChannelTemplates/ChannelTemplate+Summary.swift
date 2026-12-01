// The words a tracked-event list row shows: the status word, the message shape in one line
// ("Deploy finished · service, build, duration, region") and what it does and how much
// ("Totals duration (s) by service · 73 in 24 h", "Suggested 10:02 · not yet confirmed",
// "Off since 27 Nov"). Exports ChannelTemplate.statusTitle/shapeLine/summary.
// Dependencies: Foundation, ChannelTemplate, kitL.

import Foundation

extension ChannelTemplate.Status {
    /// "Active", "Suggested" or "Off"; the UI never says "template".
    public var title: String {
        switch self {
        case .active: kitL("Active")
        case .proposed: kitL("Suggested")
        case .disabled: kitL("Off")
        }
    }
}

extension ChannelTemplate {
    /// The title prefix and the field labels.
    public var shapeLine: String {
        let fields = spec.match.fields.joined(separator: ", ")
        guard !fields.isEmpty else { return spec.match.titlePrefix }
        return "\(spec.match.titlePrefix) · \(fields)"
    }

    /// What it does and how much. `events` is the active template's count in the chart's 24 hours.
    public func summary(events: Int?, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch status {
        case .active:
            let count = (events ?? seen).formatted()
            return kitL("\(effect) · \(count) in 24 h")
        case .proposed:
            return kitL("Suggested \(Self.moment(created, now: now, calendar: calendar)) · not yet confirmed")
        case .disabled:
            return kitL("Off since \(Self.moment(updated, now: now, calendar: calendar))")
        }
    }

    /// "Totals duration (s) by service", "Counts only, by service", "Counts only".
    public var effect: String {
        let split = spec.series
        guard let value = spec.value else {
            return split.map { kitL("Counts only, by \($0)") } ?? kitL("Counts only")
        }
        let unit = value.unit.trimmingCharacters(in: .whitespaces)
        let field = unit.isEmpty ? value.field : "\(value.field) (\(unit))"
        return split.map { kitL("Totals \(field) by \($0)") } ?? kitL("Totals \(field)")
    }

    /// A time today ("10:02"), else the date ("27 Nov").
    static func moment(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "" }
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}
