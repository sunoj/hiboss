// Home Screen chart faces, with the last server observation.
// A sample chart is used only in the system widget gallery.

import Charts
import HibossKit
import SwiftUI
import WidgetKit

enum PanelWidgetStatus {
    case choose, connect, unavailable, retry, preview, noCurrent, refreshFailed
}

struct PanelChartEntry: TimelineEntry {
    let date: Date
    var panelID: String?
    var reading: PanelWidgetReading?
    var status: PanelWidgetStatus = .choose
}

struct PanelChartWidgetView: View {
    let entry: PanelChartEntry

    let large: Bool

    init(entry: PanelChartEntry, large: Bool = false) {
        self.entry = entry
        self.large = large
    }

    private let palette = PanelMiniChartPalette(done: .green, failed: .red, active: .blue,
                                               needsYou: .orange, other: .secondary.opacity(0.45))

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 5) {
            if let reading = entry.reading {
                Text(verbatim: reading.title).font(.headline).lineLimit(2)
                if large {
                    if let value = reading.value {
                        Text(verbatim: value).font(.largeTitle.bold().monospacedDigit()).lineLimit(1)
                    }
                    if let label = reading.label {
                        Text(verbatim: label).font(.subheadline).lineLimit(2)
                    }
                } else if let value = reading.value {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: value).font(.title3.bold().monospacedDigit()).lineLimit(1)
                        if let label = reading.label { Text(verbatim: label).font(.caption).lineLimit(1) }
                    }
                } else if let label = reading.label {
                    Text(verbatim: label).font(.caption).lineLimit(1)
                }
                if let chart = reading.displayChart { draw(chart) }
                if !large { Spacer(minLength: 0) }
                Text(verbatim: reading.state.title).font(.caption2.weight(.semibold))
                if let date = reading.observed {
                    Text("Observed \(date, format: .dateTime.month().day().hour().minute())").font(.caption2)
                } else if let date = reading.published {
                    Text("Published \(date, format: .dateTime.month().day().hour().minute())").font(.caption2)
                }
            } else if entry.status == .preview {
                Label(LocalizedStringKey(large ? "Current chart" : "Live chart"),
                      systemImage: "chart.xyaxis.line").font(.headline)
                Spacer(minLength: 0)
                draw(.series([12, 15, 13, 18, 19, 17, 23], isBar: false))
                Text("Sample").font(.caption).foregroundStyle(.secondary)
            } else {
                Image(systemName: "chart.xyaxis.line").foregroundStyle(.blue)
                Text(LocalizedStringKey(large ? "Current chart" : "Live chart")).font(.headline)
                Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privacySensitive()
    }

    @ViewBuilder private func draw(_ chart: PanelMiniChart) -> some View {
        if large {
            LargePanelChart(chart: chart, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            PanelMiniChartView(chart: chart, tint: .accentColor, palette: palette)
                .frame(maxWidth: .infinity).padding(.vertical, 2)
        }
    }

    private var message: String {
        switch entry.status {
        case .choose, .preview: "Edit this widget to choose a card."
        case .noCurrent: "No active charts."
        case .refreshFailed: "Couldn’t refresh the current chart."
        case .connect: "Open HiBoss to connect."
        case .unavailable: "This card is unavailable."
        case .retry: "Couldn’t refresh. Tap to open the card."
        }
    }
}

private struct LargePanelChart: View {
    let chart: PanelMiniChart
    let palette: PanelMiniChartPalette

    var body: some View {
        switch chart {
        case let .series(values, isBar):
            Chart {
                ForEach(points(values), id: \.index) { point in
                    let x = PlottableValue.value("Sample", point.index)
                    let y = PlottableValue.value("Value", point.value)
                    if isBar { BarMark(x: x, y: y) }
                    else {
                        LineMark(x: x, y: y, series: .value("Segment", point.segment))
                        PointMark(x: x, y: y).symbolSize(14)
                    }
                }
            }
            .chartXScale(domain: 0...max(1, values.count - 1))
            .chartXAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: isBar))
            .foregroundStyle(Color.accentColor)
        case let .rows(rows):
            HStack(spacing: 18) {
                Chart(PanelRowStatus.counts(rows), id: \.0.rawValue) { status, count in
                    SectorMark(angle: .value("Count", count), innerRadius: .ratio(0.68))
                        .foregroundStyle(palette.color(status))
                        .accessibilityLabel(Text(LocalizedStringKey(statusLabel(status))))
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(PanelRowStatus.counts(rows), id: \.0.rawValue) { status, count in
                        HStack(spacing: 5) {
                            Circle().fill(palette.color(status)).frame(width: 7, height: 7)
                            Text(LocalizedStringKey(statusLabel(status)))
                            Text(verbatim: String(count)).monospacedDigit()
                        }
                    }
                }.font(.caption)
            }
        case let .progress(fraction, _):
            Gauge(value: fraction) { EmptyView() }
                .gaugeStyle(.accessoryCircularCapacity).tint(.accentColor).scaleEffect(2)
        case let .measurement(value, label, _):
            Chart {
                BarMark(x: .value("Value", value), y: .value("Metric", label))
                RuleMark(x: .value("Zero", 0)).foregroundStyle(.secondary)
            }.chartYAxis(.hidden).foregroundStyle(Color.accentColor)
        case .timeline:
            PanelMiniChartView(chart: chart, tint: .accentColor, palette: palette)
        }
    }

    private func points(_ values: [Double?]) -> [(index: Int, value: Double, segment: Int)] {
        var segment = 0
        return values.enumerated().compactMap { index, value in
            guard let value else {
                segment += 1
                return nil
            }
            return (index, value, segment)
        }
    }

    private func statusLabel(_ status: PanelRowStatus) -> String {
        switch status {
        case .done: "Completed"
        case .failed: "Failed"
        case .active: "In progress"
        case .needsYou: "Needs input"
        case .other: "Other"
        }
    }
}
