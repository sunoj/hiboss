// Native BarChart with named categories: horizontal rows of name, bar and value, or vertical bars
// labelled underneath; bars past the threshold and their values take its tone, and a footnote
// states the unit, the scale and the threshold.
// Exports: PanelNativeBars inside HibossKit.
// Dependencies: SwiftUI, Charts, PanelBarsModel and PanelDisplayStyle.

import Charts
import SwiftUI

struct PanelNativeBars: View {
    let model: PanelBarsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelCaption(title: model.label)
            if model.rows.isEmpty {
                Text(kitL("No samples yet")).font(PanelStyle.caption).foregroundStyle(.secondary)
            } else if model.horizontal {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(model.rows) { row in HorizontalBar(row: row) }
                }
            } else {
                vertical.frame(height: 150)
            }
            if let footnote = model.footnote {
                Text(verbatim: footnote).font(PanelStyle.caption).foregroundStyle(.secondary)
            }
        }
        .panelFigure()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.label)
        .accessibilityValue(model.rows.map { "\($0.label) \($0.value?.formatted() ?? kitL("gap"))" }
            .formatted(.list(type: .and, width: .narrow)))
    }

    private var vertical: some View {
        Chart(model.rows.filter { $0.value != nil }) { row in
            BarMark(x: .value(kitL("Category"), row.label), y: .value(model.unit ?? kitL("Value"), row.value ?? 0),
                    width: .ratio(0.6))
                .foregroundStyle(row.tone.color).cornerRadius(3)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(PanelStyle.hairline)
                AxisValueLabel()
            }
        }
    }
}

private struct HorizontalBar: View {
    let row: PanelBarRow

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: row.label).font(PanelStyle.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 112, alignment: .leading)
            Capsule().fill(PanelStyle.track).frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule().fill(row.tone.color).frame(width: proxy.size.width * row.fraction)
                    }
                }
            Text(verbatim: row.value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—")
                .font(PanelStyle.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(row.value == nil ? .secondary : row.tone == .active ? .primary : row.tone.text)
                .frame(minWidth: 48, alignment: .trailing)
        }
    }
}
