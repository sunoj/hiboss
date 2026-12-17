// Native LineChart and BarChart: a labelled plot with an axis, gaps left open, and a stated
// sample count; a series without samples says so instead of drawing an empty box.
// Exports: PanelNativeChart inside HibossKit.
// Dependencies: SwiftUI, Charts and PanelChartModel.

import Charts
import SwiftUI

struct PanelNativeChart: View {
    let model: PanelChartModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if model.sampleCount == 0 {
                Text(model.values.isEmpty ? kitL("No samples yet")
                    : kitL("No samples yet · gaps: \(model.gapCount)"))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            } else {
                plot.frame(height: 120)
                Text(verbatim: model.countText).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.label ?? kitL("Chart"))
        .accessibilityValue(model.values.map { $0.map { $0.formatted() } ?? kitL("gap") }
            .formatted(.list(type: .and, width: .narrow)))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let label = model.label {
                Text(verbatim: label).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
            if let unit = model.unit {
                Text(verbatim: unit).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let last = model.last {
                Text(verbatim: last.formatted()).font(.subheadline.monospacedDigit().weight(.semibold))
            }
        }
    }

    private var plot: some View {
        let samples = model.samples
        let unit = model.unit ?? kitL("Value")
        return Chart(samples) { sample in
            switch model.kind {
            case .bar:
                BarMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(unit, sample.value))
                    .foregroundStyle(Color.accentColor).cornerRadius(2)
            case .line:
                LineMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(unit, sample.value),
                         series: .value(kitL("Segment"), sample.segment))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if Self.isolated(sample, in: samples) || sample.id == samples.last?.id {
                    PointMark(x: .value(kitL("Sample"), sample.id + 1), y: .value(unit, sample.value))
                        .foregroundStyle(Color.accentColor).symbolSize(20)
                }
            }
        }
        .chartXScale(domain: 0.5...Double(max(1, model.values.count)) + 0.5)
        .chartYScale(domain: model.domain)
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
    }

    /// A sample with a gap on both sides has no line, so it is drawn as a point.
    private static func isolated(_ sample: PanelChartSample, in samples: [PanelChartSample]) -> Bool {
        samples.count { $0.segment == sample.segment } == 1
    }
}
