// A Metric in the panel detail: a hairline card with its label, the value as the hero, and in
// catalog v3 a sparkline of its trend in the metric's tone and a short note.
// Exports: PanelMetricCard and PanelSparkline inside HibossKit.
// Dependencies: SwiftUI, PanelChartModel.samples and PanelDisplayStyle.

import SwiftUI

struct PanelMetricCard: View {
    let label: String
    let value: String
    let unit: String?
    var trend: [Double?] = []
    var note: String?
    var tone: PanelTone = .active

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(PanelStyle.caption).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            (Text(verbatim: value).font(PanelStyle.metric)
                + Text(verbatim: unit.map { " \($0)" } ?? "").font(PanelStyle.caption).foregroundColor(.secondary))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if trend.count { $0 != nil } >= 2 {
                ZStack {
                    PanelSparkline(values: trend, part: .bridges)
                        .stroke(tone.color.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 3]))
                    PanelSparkline(values: trend, part: .samples)
                        .stroke(tone.color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                }
                    .frame(height: 30)
                    .accessibilityHidden(true)
            }
            if let note, !note.isEmpty {
                Text(verbatim: note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .panelFigure(vertical: 12, horizontal: 14)
        .accessibilityElement(children: .combine)
    }
}

/// A trend line without axes. The samples are one shape and the dashed bridges over gaps another,
/// so each takes its own stroke.
struct PanelSparkline: Shape {
    enum Part { case samples, bridges }
    let values: [Double?]
    let part: Part

    func path(in rect: CGRect) -> Path {
        let numbers = values.compactMap { $0 }
        guard let low = numbers.min(), let high = numbers.max(), values.count > 1 else { return Path() }
        let range = high > low ? high - low : 1
        let inset: CGFloat = 2
        let step = (rect.width - inset * 2) / CGFloat(values.count - 1)
        func point(_ index: Int, _ value: Double) -> CGPoint {
            let y = high > low ? (high - value) / range : 0.5
            return CGPoint(x: rect.minX + inset + step * CGFloat(index),
                           y: rect.minY + inset + (rect.height - inset * 2) * y)
        }
        var path = Path()
        var previous: (index: Int, value: Double)?
        var gapSince = false
        for (index, value) in values.enumerated() {
            guard let value else { gapSince = previous != nil; continue }
            let here = point(index, value)
            switch part {
            case .samples:
                if previous != nil && !gapSince { path.addLine(to: here) } else { path.move(to: here) }
            case .bridges:
                if let previous, gapSince {
                    path.move(to: point(previous.index, previous.value))
                    path.addLine(to: here)
                }
            }
            previous = (index, value)
            gapSince = false
        }
        return path
    }
}
