// Native LineChart and unnamed BarChart in a hairline figure: the caption states how many samples
// the chart holds, the axis is labelled at round values, a gap inside the series is
// bridged by a dashed line, and the latest value is marked; a series without samples says so instead of drawing.
// Exports: PanelNativeChart inside HibossKit.
// Dependencies: SwiftUI, Charts, PanelChartModel and PanelDisplayStyle.

import Charts
import SwiftUI

struct PanelNativeChart: View {
    let model: PanelChartModel
    private let tint = PanelTone.active.color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelCaption(title: model.label ?? kitL("Chart"), unit: model.unit,
                         note: model.sampleCount == 0 ? nil : model.countText)
            if model.sampleCount == 0 {
                Text(verbatim: model.emptyText).font(PanelStyle.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(PanelStyle.track.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            } else {
                plot.frame(height: 140)
            }
        }
        .panelFigure()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.label ?? kitL("Chart"))
        .accessibilityValue(model.values.map { $0.map { $0.formatted() } ?? kitL("gap") }
            .formatted(.list(type: .and, width: .narrow)))
    }

    private var plot: some View {
        let samples = model.samples
        let unit = model.unit ?? kitL("Value")
        let axis = model.axis
        return Chart {
            if model.kind == .line {
                ForEach(Array(model.bridges.enumerated()), id: \.offset) { index, bridge in
                    ForEach([bridge.from, bridge.to]) { end in
                        LineMark(x: .value(kitL("Sample"), Double(end.id + 1)), y: .value(unit, end.value),
                                 series: .value(kitL("Segment"), "gap-\(index)"))
                            .foregroundStyle(tint.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [3, 4]))
                    }
                }
            }
            ForEach(samples) { sample in
                mark(sample, unit: unit, isolated: Self.isolated(sample, in: samples))
            }
            if model.kind == .line, model.markLast, let last = samples.last {
                PointMark(x: .value(kitL("Sample"), Double(last.id + 1)), y: .value(unit, last.value))
                    .foregroundStyle(tint).symbolSize(44)
                    .annotation(position: .top, alignment: .trailing, spacing: 4) {
                        Text(verbatim: last.value.formatted())
                            .font(PanelStyle.caption.weight(.bold)).monospacedDigit()
                    }
            }
        }
        .chartXScale(domain: 0.5...(Double(model.span) + 0.5))
        .chartYScale(domain: axis.domain)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: axis.ticks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(PanelStyle.hairline)
                AxisValueLabel { Text(verbatim: value.as(Double.self)?.formatted() ?? "") }
            }
        }
    }

    @ChartContentBuilder
    private func mark(_ sample: PanelChartSample, unit: String, isolated: Bool) -> some ChartContent {
        let x = PlottableValue.value(kitL("Sample"), Double(sample.id + 1))
        let y = PlottableValue.value(unit, sample.value)
        if model.kind == .bar {
            BarMark(x: x, y: y, width: .ratio(0.7)).foregroundStyle(tint).cornerRadius(3)
        } else {
            LineMark(x: x, y: y, series: .value(kitL("Segment"), "line-\(sample.segment)"))
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if isolated {
                PointMark(x: x, y: y).foregroundStyle(tint).symbolSize(20)
            }
        }
    }

    /// A sample with a gap on both sides has no line, so it is drawn as a point.
    private static func isolated(_ sample: PanelChartSample, in samples: [PanelChartSample]) -> Bool {
        samples.count { $0.segment == sample.segment } == 1
    }
}
