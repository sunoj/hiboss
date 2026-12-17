// The mini chart on a Watching card: a row strip, a sparkline, bars or a progress bar.
// Shared by the iOS and macOS Today cards; each app supplies its palette.
// Exports: PanelMiniChartView and PanelMiniChartPalette.
// Dependencies: SwiftUI, PanelMiniChart and PanelRowStatus.

import SwiftUI

public struct PanelMiniChartPalette {
    public var done: Color
    public var failed: Color
    public var active: Color
    public var needsYou: Color
    public var other: Color

    public init(done: Color, failed: Color, active: Color, needsYou: Color, other: Color) {
        self.done = done
        self.failed = failed
        self.active = active
        self.needsYou = needsYou
        self.other = other
    }

    public func color(_ status: PanelRowStatus) -> Color {
        switch status {
        case .done: done
        case .failed: failed
        case .active: active
        case .needsYou: needsYou
        case .other: other
        }
    }
}

public struct PanelMiniChartView: View {
    let chart: PanelMiniChart
    let tint: Color
    let palette: PanelMiniChartPalette

    public init(chart: PanelMiniChart, tint: Color, palette: PanelMiniChartPalette) {
        self.chart = chart
        self.tint = tint
        self.palette = palette
    }

    public var body: some View {
        switch chart {
        case let .measurement(value, label, unit):
            PanelMeasurementChart(value: value, label: label, unit: unit, tint: tint)
        case let .timeline(published, observed):
            PanelObservationTimeline(published: published, observed: observed, tint: tint)
        case let .rows(rows):
            RowStrip(rows: rows, palette: palette).frame(height: 10)
        case let .series(values, isBar):
            if isBar {
                MiniBars(values: values).fill(tint).frame(height: 26)
            } else {
                ZStack {
                    Sparkline(values: values, closed: true)
                        .fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0)],
                                             startPoint: .top, endPoint: .bottom))
                    Sparkline(values: values, closed: false, bridges: true)
                        .stroke(tint.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 3]))
                    Sparkline(values: values, closed: false).stroke(tint, lineWidth: 1.5)
                }
                .frame(height: 26)
            }
        case let .progress(fraction, label):
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.18))
                    Capsule().fill(tint).frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 6)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
        }
    }
}

/// One cell per row while rows fit; past that, one proportional segment per status.
private struct RowStrip: View {
    let rows: [PanelRowStatus]
    let palette: PanelMiniChartPalette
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
                        .fill(palette.color(segment.0))
                        .frame(width: max(2, unit * CGFloat(segment.1)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A line through the readings; a gap is a break in the line, never a drop to zero. With
/// `bridges` the shape is instead the dashed links across gaps inside the series.
private struct Sparkline: Shape {
    let values: [Double?]
    /// A closed path fills the area under the line; gaps split it into separate areas.
    let closed: Bool
    var bridges = false

    func path(in rect: CGRect) -> Path {
        let readings = values.compactMap { $0 }.filter(\.isFinite)
        guard let low = readings.min(), let high = readings.max(), !values.isEmpty else { return Path() }
        var path = Path()
        var run: [CGPoint] = []
        var lastPoint: CGPoint?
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
        var broken = false
        for (index, reading) in values.enumerated() {
            guard let reading, reading.isFinite else {
                if bridges { broken = lastPoint != nil } else { flush() }
                continue
            }
            let x = values.count == 1 ? rect.midX : rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let fraction = high == low ? 0.5 : (reading - low) / (high - low)
            let point = CGPoint(x: x, y: rect.height * (1 - fraction))
            if bridges {
                if broken, let lastPoint { path.move(to: lastPoint); path.addLine(to: point) }
                broken = false
                lastPoint = point
            } else {
                run.append(point)
            }
        }
        if !bridges { flush() }
        return path
    }
}

/// Bars grow from zero, up for positive and down for negative; zero is a hairline and a gap is nothing.
private struct MiniBars: Shape {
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
