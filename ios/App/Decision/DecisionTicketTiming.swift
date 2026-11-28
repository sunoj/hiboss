// Countdown and timeout consequence for DecisionTicket.
// Dependencies: DecisionTiming interprets the message deadline and declared default.

import HibossKit
import SwiftUI

struct DecisionTicketClock: View {
    let message: HistoryMessage
    let tint: Color
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 44

    var body: some View {
        if let deadline = DecisionTiming(message: message).deadline {
            let time = deadline.formatted(date: .omitted, time: .shortened)
            HStack(spacing: 10) {
                CountdownText(deadline: deadline, tint: tint, bare: true, ticketStyle: true)
                    .font(.system(size: clockSize, weight: .semibold))
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                    .accessibilityIdentifier("decision-deadline")
                VStack(alignment: .leading, spacing: 1) {
                    Text("left")
                    Text("answer by \(time)")
                }
                .font(.footnote).foregroundStyle(Theme.ink2)
            }
        } else {
            Text("No deadline").font(.footnote).foregroundStyle(Theme.ink2)
        }
    }
}

struct DecisionTicketDefault: View {
    let message: HistoryMessage

    var body: some View {
        let timing = DecisionTiming(message: message)
        if let deadline = timing.deadline {
            let time = deadline.formatted(date: .omitted, time: .shortened)
            Group {
                if let option = timing.declaredDefault {
                    let index = message.options.firstIndex(where: timing.isAutoDefault)
                    let choice = index.map {
                        "\(DecisionTicketOption.key(at: $0)), “\(option)”"
                    } ?? option
                    Text("If no answer by \(time), the agent takes \(choice). This is not an approval.")
                } else {
                    Text("No default: if unanswered, it expires at \(time).")
                }
            }
            .font(.footnote).foregroundStyle(Theme.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("decision-timing-\(message.id.rawValue)")
        }
    }
}
