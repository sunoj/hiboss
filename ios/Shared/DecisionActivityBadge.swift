// The single leading indicator for compact and minimal Live Activities with reduced width.
// Depends on the shared activity state, priority palette and timer interval.

import SwiftUI

struct DecisionActivityBadge: View {
    let state: DecisionActivityAttributes.ContentState

    var body: some View {
        let color = DecisionActivityPriority.color(state.priority)
        ZStack {
            Circle().strokeBorder(color.opacity(0.35), lineWidth: 2)
            if state.completion != nil {
                Image(systemName: "checkmark").font(.caption.bold())
            } else if let deadline = state.deadline {
                if let range = DecisionTimerRange.progress(from: state.askedAt, until: deadline) {
                    ProgressView(timerInterval: range, countsDown: true) { EmptyView() } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                }
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let seconds = max(0, deadline.timeIntervalSince(context.date))
                    Text(verbatim: Self.shortTime(seconds: seconds))
                        .font(.caption2.monospacedDigit())
                }
            } else {
                Text(verbatim: "?").font(.caption.bold())
            }
        }
        .tint(color)
        .foregroundStyle(.white)
        .frame(width: 28, height: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.completion == nil ? Text("Decision waiting") : Text("Completed"))
    }

    static func shortTime(seconds: TimeInterval) -> String {
        if seconds < 3600 { return Int(ceil(seconds / 60)).formatted() }
        return Duration.seconds(seconds).formatted(.units(allowed: [.hours], width: .narrow))
    }
}
