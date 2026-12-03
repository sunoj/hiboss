// Compact charts for a single measured quantity and for retained lifecycle timestamps.
// A timeline displays only events recorded for the card.

import SwiftUI

struct PanelMeasurementChart: View {
    let value: Double
    let label: String
    let unit: String?
    let tint: Color

    private var bound: Double {
        guard value != 0 else { return 1 }
        let rounded = pow(10, ceil(log10(abs(value))))
        return rounded.isFinite ? max(rounded, abs(value)) : abs(value)
    }

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { proxy in
                ZStack(alignment: value < 0 ? .trailing : .leading) {
                    Capsule().fill(tint.opacity(0.18))
                    Capsule().fill(tint).frame(width: max(1, proxy.size.width * min(1, abs(value) / bound)))
                }
            }
            .frame(height: 4)
            HStack {
                Text(verbatim: (value < 0 ? -bound : 0).formatted())
                Spacer()
                Text(verbatim: [label, unit].compactMap { $0 }.joined(separator: " · ")).lineLimit(1)
                Spacer()
                Text(verbatim: (value < 0 ? 0 : bound).formatted())
            }
            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: [value.formatted(), unit].compactMap { $0 }.joined(separator: " ")))
    }
}

struct PanelObservationTimeline: View {
    let published: Date?
    let observed: Date?
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            if let published { event(kitL("Published"), published) }
            if published != nil, observed != nil {
                Rectangle().fill(tint.opacity(0.45)).frame(maxWidth: .infinity).frame(height: 1)
            }
            if let observed { event(kitL("Observed"), observed) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func timestamp(_ date: Date) -> String {
        if let published, let observed, !Calendar.current.isDate(published, inSameDayAs: observed) {
            return date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
        }
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func event(_ label: String, _ date: Date) -> some View {
        HStack(spacing: 4) {
            Circle().fill(tint).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: label).foregroundStyle(.secondary)
                Text(verbatim: timestamp(date)).monospacedDigit()
                    .accessibilityLabel(Text(verbatim: date.formatted()))
            }
            .font(.caption2)
        }
    }
}
