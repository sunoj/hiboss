// A live countdown to a deadline, ticking once per second until it expires.
// Exports: CountdownText view used on pending decision cards.
// Dependencies: SwiftUI TimelineView for tick scheduling.

import SwiftUI

struct CountdownText: View {
    let deadline: Date
    var tint: Color = Theme.ink2
    /// A row's trailing clock drops the word "left"; the colour already says it is a deadline.
    var bare = false
    var ticketStyle = false

    /// Under two minutes the clock reads as a live emergency, not metadata.
    private let urgentWindow: TimeInterval = 120
    /// Under five minutes it should still pull the eye.
    private let warnWindow: TimeInterval = 300

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            text(at: context.date)
        }
    }

    func text(at date: Date) -> some View {
        let remaining = deadline.timeIntervalSince(date)
        return Text(verbatim: remaining <= 0 ? String(localized: "Expired")
                    : bare ? format(remaining) : String(localized: "\(format(remaining)) left"))
            .monospacedDigit()
            .fontWeight(ticketStyle || (remaining > 0 && remaining <= warnWindow) ? .semibold : .regular)
            .foregroundStyle(color(for: remaining))
    }

    private func color(for remaining: TimeInterval) -> Color {
        if remaining <= 0 { return Theme.ink2 }
        if ticketStyle { return tint }
        if remaining <= urgentWindow { return Theme.warn }
        if remaining <= warnWindow { return Theme.warn }
        return tint
    }

    /// h:mm:ss for long windows, m:ss otherwise — never a bare minute overflow.
    private func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if ticketStyle && total >= 3600 {
            return Duration.seconds(total).formatted(.units(
                allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .show(length: 2)
            ))
        }
        let pattern: Duration.TimeFormatStyle.Pattern = total >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(total).formatted(.time(pattern: pattern))
    }
}
