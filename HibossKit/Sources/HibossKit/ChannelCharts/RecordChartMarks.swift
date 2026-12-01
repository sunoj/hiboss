// The marks and table of a record chart card: the running total line (templates with a number),
// events per hour as bars with hairline stubs for empty hours, the hour axis, and the series table
// (split-by value · count · total). Exports internal RecordChartMarks and RecordChartDescriptor.
// Dependencies: SwiftUI, Charts, RecordChart, RecordFormat, BotChip, BotChannelPalette.

import Charts
import SwiftUI

struct RecordChartMarks: View {
    let chart: RecordChart
    let style: RecordChartStyle
    let palette: BotChannelPalette

    private var showsLine: Bool { chart.hasValue && chart.valued > 0 }

    var body: some View {
        if showsLine {
            caption(kitL("Running total"))
            Chart(Array(chart.cumulative.enumerated()), id: \.offset) { point in
                LineMark(x: .value(kitL("Hour"), point.offset), y: .value(kitL("Total"), point.element))
                    .lineStyle(StrokeStyle(lineWidth: 2)).foregroundStyle(palette.live)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).chartXScale(domain: 0...max(1, chart.buckets.count - 1))
            .frame(height: 44)
        }
        caption(kitL("\(chart.name) per hour"))
        bars.frame(height: 44)
        axis
    }

    /// One bar per hour; empty hours draw a hairline stub so the day still reads as 24 slots.
    var bars: some View {
        let peak = max(1, chart.buckets.map(\.events).max() ?? 1)
        let stub = Double(peak) * 0.08
        return Chart(chart.buckets) { bucket in
            BarMark(x: .value(kitL("Hour"), bucket.hour),
                    y: .value(chart.name, bucket.events == 0 ? stub : Double(bucket.events)))
                .foregroundStyle(bucket.events == 0 ? palette.hairline : palette.live)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: 0...Double(peak))
    }

    private var axis: some View {
        let marks = style == .wide ? [0, 6, 12, 18] : [0, 12]
        return HStack {
            ForEach(marks, id: \.self) { index in
                Text(verbatim: hourLabel(index)).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(kitL("now")).frame(alignment: .trailing)
        }
        .font(.caption2).monospacedDigit().foregroundStyle(palette.tertiary)
    }

    private func hourLabel(_ index: Int) -> String {
        guard chart.buckets.indices.contains(index) else { return "" }
        return "\(chart.buckets[index].hour.suffix(2)):00"
    }

    /// Split-by value as a tag, its count, and its total when the template has a number.
    @ViewBuilder var seriesTable: some View {
        if !chart.series.isEmpty {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(chart.series) { row in
                    GridRow {
                        BotChip(text: row.series, tag: true, palette: palette, small: true)
                        Text(verbatim: RecordFormat.count(row.events, chart.name)).foregroundStyle(palette.secondary)
                            .gridColumnAlignment(.trailing)
                        if chart.hasValue {
                            Text(verbatim: row.valued == 0 ? "—" : chart.format(units: row.valueUnits))
                                .gridColumnAlignment(.trailing)
                        }
                    }
                    .font(.footnote).monospacedDigit().lineLimit(1)
                }
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(.caption).foregroundStyle(palette.tertiary)
    }
}

/// "Hourly values" for VoiceOver's audio graph and chart rotor: events per UTC hour.
struct RecordChartDescriptor: AXChartDescriptorRepresentable {
    let chart: RecordChart

    func makeChartDescriptor() -> AXChartDescriptor {
        let hours = chart.buckets.map { "\($0.hour.suffix(2)):00 UTC" }
        let peak = Double(max(1, chart.buckets.map(\.events).max() ?? 1))
        let x = AXCategoricalDataAxisDescriptor(title: kitL("Hour"), categoryOrder: hours)
        let name = chart.name
        let y = AXNumericDataAxisDescriptor(title: name, range: 0...peak, gridlinePositions: []) {
            RecordFormat.count(Int($0), name)
        }
        let points = zip(hours, chart.buckets).map { AXDataPoint(x: $0, y: Double($1.events)) }
        let series = AXDataSeriesDescriptor(name: kitL("Hourly values"), isContinuous: false, dataPoints: points)
        return AXChartDescriptor(title: kitL("\(chart.name), last 24 hours"), summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}
