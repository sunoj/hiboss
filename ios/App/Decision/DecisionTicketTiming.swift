// Countdown and timeout consequence for DecisionTicket.
// Dependencies: DecisionTiming interprets the message deadline and declared default.

import HibossKit
import SwiftUI

struct DecisionTicketClock: View {
    let timing: DecisionTiming
    let now: Date
    let tint: Color
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 44

    var body: some View {
        if let deadline = timing.deadline {
            let time = deadline.formatted(date: .omitted, time: .shortened)
            HStack(spacing: 10) {
                CountdownText(deadline: deadline, tint: tint, bare: true, ticketStyle: true).text(at: now)
                    .font(.system(size: clockSize, weight: .semibold))
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                    .accessibilityIdentifier("decision-deadline")
                if timing.expiresAt != nil {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("left")
                        Text("answer by \(time)")
                    }
                    .font(.footnote).foregroundStyle(Theme.ink2)
                }
            }
        } else {
            Text("No deadline").font(.footnote).foregroundStyle(Theme.ink2)
        }
    }
}

struct DecisionTicketDefault: View {
    let message: HistoryMessage
    let timing: DecisionTiming

    var body: some View {
        if let deadline = timing.deadline {
            let time = deadline.formatted(date: .omitted, time: .shortened)
            Group {
                if let option = timing.declaredDefault {
                    let choice = keyedChoice(option)
                    if timing.expiresAt != nil {
                        Text("If no answer by \(time), the agent takes \(choice). This is not an approval.")
                    } else {
                        // Facts only: another device may have answered before the deadline, and the
                        // outcome shows once the server confirms it.
                        Text("Expired at \(time). The default was \(choice). This is not an approval.")
                    }
                } else if timing.expiresAt != nil {
                    Text("No default: if unanswered, it expires at \(time).")
                } else {
                    Text("No default: the decision expired at \(time).")
                }
            }
            .font(.footnote).foregroundStyle(Theme.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("decision-timing-\(message.id.rawValue)")
        }
    }

    private func keyedChoice(_ option: String) -> String {
        let trimmed = option.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = message.options.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
        }) else { return option }
        return "\(DecisionTicketOption.key(at: index)), “\(option)”"
    }
}
