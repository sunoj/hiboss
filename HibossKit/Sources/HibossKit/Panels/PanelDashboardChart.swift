// Native, accessible sparkline summaries for the dashboard; a gap inside a series is a dashed bridge.
// Exports: PanelDashboardChart and PanelDashboardTable inside HibossKit.
// Dependencies: SwiftUI, Charts, PanelDashboardSeries and PanelChartModel's gap segments.

import Charts
import SwiftUI

struct PanelDashboardChart: View {
    let series: PanelDashboardSeries
    let accent: Color

    private var samples: [PanelChartSample] { PanelChartModel.samples(series.values) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: series.label).lineLimit(2)
                Spacer(minLength: 4)
                if let unit = series.unit { Text(verbatim: unit).fixedSize() }
            }
            .font(.caption).foregroundStyle(.secondary)
            if samples.isEmpty {
                Text(kitL("No samples yet")).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                plot.frame(height: 44)
            }
        }
    }

    private var plot: some View {
        let unit = series.unit ?? kitL("Value")
        return Chart {
            if !series.isBar {
                // A gap inside the series is bridged by a faint dashed line, which claims no values.
                ForEach(Array(PanelChartModel.bridges(samples).enumerated()), id: \.offset) { index, bridge in
                    ForEach([bridge.from, bridge.to]) { end in
                        LineMark(x: .value(kitL("Sample"), end.id + 1), y: .value(unit, end.value),
                                 series: .value(kitL("Segment"), "gap-\(index)"))
                            .foregroundStyle(accent.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
                    }
                }
            }
            ForEach(samples) { sample in mark(sample, unit: unit) }
        }
        .chartXScale(domain: 0.5...Double(max(1, series.values.count)) + 0.5)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityLabel(series.label)
        .accessibilityValue(series.values.map { $0.map { $0.formatted() } ?? kitL("gap") }.formatted(.list(type: .and, width: .narrow)))
    }

    @ChartContentBuilder
    private func mark(_ sample: PanelChartSample, unit: String) -> some ChartContent {
            if series.isBar {
                BarMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(series.unit ?? kitL("Value"), sample.value), width: .fixed(16))
                    .foregroundStyle(accent).cornerRadius(3)
            } else {
                LineMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(series.unit ?? kitL("Value"), sample.value),
                         series: .value(kitL("Segment"), "line-\(sample.segment)"))
                    .foregroundStyle(accent).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(series.unit ?? kitL("Value"), sample.value))
                    .foregroundStyle(accent).symbolSize(14)
            }
    }
}

struct PanelDashboardTable: View {
    let definition: [String: PanelValue]

    private var columns: [[String: PanelValue]] {
        Array((definition["columns"]?.array ?? []).compactMap(\.object).prefix(3))
    }

    var body: some View {
        let rows = definition["rows"]?.array ?? []
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: definition["label"]?.string ?? kitL("Table")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                GridRow {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        Text(verbatim: column["label"]?.string ?? column["id"]?.string ?? "")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(rows.prefix(2).enumerated()), id: \.offset) { _, row in
                    Divider().gridCellColumns(max(1, columns.count))
                    GridRow {
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                            Text(verbatim: row.object?[column["id"]?.string ?? ""]?.formattedText ?? "—")
                                .font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            if rows.count > 2 {
                Text(kitL("\(rows.count - 2) more rows in panel")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
