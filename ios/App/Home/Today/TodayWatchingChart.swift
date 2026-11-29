// The mini chart on a Today Watching card: a row strip, a sparkline or a progress bar.
// Exports: TodayWatchingChart and TodayRowsLegend.
// Dependencies: SwiftUI, HibossKit PanelMiniChart and PanelRowStatus, Theme.

import HibossKit
import SwiftUI

struct TodayWatchingChart: View {
    let chart: PanelMiniChart
    let tint: Color

    var body: some View {
        switch chart {
        case let .rows(rows):
            TodayRowStrip(rows: rows).frame(height: 10)
        case let .series(values, isBar):
            if isBar {
                TodayBars(values: values).fill(tint).frame(height: 26)
            } else {
                ZStack {
                    TodaySparkline(values: values, closed: true)
                        .fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0)],
                                             startPoint: .top, endPoint: .bottom))
                    TodaySparkline(values: values, closed: false).stroke(tint, lineWidth: 1.5)
                }
                .frame(height: 26)
            }
        case let .progress(fraction, label):
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.18))
                    Capsule().fill(tint).frame(width: max(6, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
        }
    }
}

extension PanelRowStatus {
    var color: Color {
        switch self {
        case .done: Theme.positive
        case .failed: Theme.negative
        case .active: Theme.live
        case .needsYou: Theme.warn
        case .other: Theme.ink4
        }
    }
}

/// One cell per row while rows fit; past that, one proportional segment per status.
private struct TodayRowStrip: View {
    let rows: [PanelRowStatus]
    private static let cellLimit = 24

    var body: some View {
        let segments: [(PanelRowStatus, Int)] = rows.count <= Self.cellLimit
            ? rows.map { ($0, 1) } : PanelRowStatus.counts(rows)
        GeometryReader { proxy in
            let gap: CGFloat = 2
            let unit = (proxy.size.width - gap * CGFloat(segments.count - 1)) / CGFloat(max(1, rows.count))
            HStack(spacing: gap) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(segment.0.color)
                        .frame(width: max(2, unit * CGFloat(segment.1)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// "3/8 done · 1 failed": the row strip's denominator is the table itself.
struct TodayRowsLegend: View {
    let rows: [PanelRowStatus]

    var body: some View {
        let done = rows.filter { $0 == .done }.count
        let failed = rows.filter { $0 == .failed }.count
        HStack(spacing: 4) {
            Text("\(done)/\(rows.count) done").monospacedDigit()
            if failed > 0 {
                Text(verbatim: "·")
                Text("\(failed) failed").monospacedDigit().foregroundStyle(Theme.negative)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct TodaySparkline: Shape {
    let values: [Double?]
    /// A closed path fills the area under the line; gaps split it into separate areas.
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        let readings = values.compactMap { $0 }.filter(\.isFinite)
        guard let low = readings.min(), let high = readings.max(), !values.isEmpty else { return Path() }
        var path = Path()
        var run: [CGPoint] = []
        func flush() {
            guard let first = run.first, let last = run.last else { return }
            if run.count == 1 {
                // A lone reading between gaps is a dot, not nothing.
                let x = min(max(first.x, rect.minX + 1.5), rect.maxX - 1.5)
                path.addEllipse(in: CGRect(x: x - 1.5, y: first.y - 1.5, width: 3, height: 3))
                run.removeAll()
                return
            }
            path.move(to: first)
            run.dropFirst().forEach { path.addLine(to: $0) }
            if closed {
                path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
                path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
                path.closeSubpath()
            }
            run.removeAll()
        }
        for (index, reading) in values.enumerated() {
            guard let reading, reading.isFinite else { flush(); continue }
            let x = values.count == 1 ? rect.midX : rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let fraction = high == low ? 0.5 : (reading - low) / (high - low)
            run.append(CGPoint(x: x, y: rect.height * (1 - fraction)))
        }
        flush()
        return path
    }
}

/// Bars grow from zero, up for positive and down for negative; zero is a hairline and a gap is nothing.
private struct TodayBars: Shape {
    let values: [Double?]

    func path(in rect: CGRect) -> Path {
        let readings = values.compactMap { $0 }.filter(\.isFinite)
        guard let lowest = readings.min(), let highest = readings.max(), !values.isEmpty else { return Path() }
        let low = min(0, lowest)
        // An all-zero series still has a scale, so its zeros draw as hairlines on the baseline.
        let span = max(max(0, highest) - low, 1)
        let zero = rect.maxY - rect.height * CGFloat(-low / span)
        let slot = rect.width / CGFloat(values.count)
        var path = Path()
        for (index, value) in values.enumerated() {
            guard let value, value.isFinite else { continue }
            let y = rect.maxY - rect.height * CGFloat((value - low) / span)
            let height = max(1, abs(zero - y))
            let top = min(min(y, zero), rect.maxY - height)
            path.addRoundedRect(in: CGRect(x: CGFloat(index) * slot + slot * 0.15, y: top,
                                           width: slot * 0.7, height: height),
                                cornerSize: CGSize(width: 1.5, height: 1.5))
        }
        return path
    }
}
