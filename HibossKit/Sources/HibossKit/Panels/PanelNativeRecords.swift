// Native Timeline and Compare (catalog v4): a record of what happened, newest first, and two or
// three options side by side with the better value per row and the stated recommendation.
// Exports: PanelNativeTimeline and PanelNativeCompare inside HibossKit.
// Dependencies: SwiftUI, PanelTimelineModel, PanelCompareModel and PanelDisplayStyle.

import SwiftUI

struct PanelNativeTimeline: View {
    let model: PanelTimelineModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelCaption(title: model.label)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.events) { event in
                        row(event, now: context.date, last: event.id == model.events.last?.id)
                    }
                }
            }
            if model.hidden > 0 {
                Text(kitL("\(model.hidden) earlier events")).font(PanelStyle.caption).foregroundStyle(.secondary)
            }
        }
        .panelFigure()
    }

    private func row(_ event: PanelTimelineModel.Event, now: Date, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: event.at.map { $0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)) } ?? "")
                .font(PanelStyle.caption).foregroundStyle(.secondary).monospacedDigit()
                .frame(minWidth: 64, alignment: .trailing)
            VStack(spacing: 0) {
                Circle().fill(event.tone.color).frame(width: 9, height: 9).padding(.top, 4)
                Rectangle().fill(last ? Color.clear : PanelStyle.track).frame(width: 2).frame(maxHeight: .infinity)
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: event.label).font(PanelStyle.cell.weight(.medium))
                if let detail = event.detail {
                    Text(verbatim: detail).font(PanelStyle.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, last ? 0 : 10)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct PanelNativeCompare: View {
    let model: PanelCompareModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelCaption(title: model.label)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 0) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    ForEach(model.options) { option in
                        Text(verbatim: option.label).font(PanelStyle.cell.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.bottom, 6)
                ForEach(model.rows) { row in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow(alignment: .firstTextBaseline) {
                        Text(verbatim: row.label).font(PanelStyle.caption).foregroundStyle(.secondary)
                        ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in self.cell(cell) }
                    }
                    .padding(.vertical, 7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let recommended = model.recommended {
                Label {
                    Text(kitL("Recommended: \(recommended.label)")).fontWeight(.semibold)
                        + Text(verbatim: recommended.reason.isEmpty ? "" : " · " + recommended.reason)
                } icon: { Image(systemName: "hand.thumbsup") }
                    .font(PanelStyle.caption).foregroundStyle(PanelTone.active.text)
                    .padding(.vertical, 8).padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PanelTone.active.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .panelFigure()
    }

    private func cell(_ cell: PanelCompareModel.Cell) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: cell.text).font(cell.best ? PanelStyle.cell.weight(.semibold) : PanelStyle.cell)
                .foregroundStyle(cell.best ? PanelTone.positive.text : .primary).monospacedDigit()
            if cell.best {
                Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(PanelTone.positive.text)
                    .accessibilityLabel(kitL("Better"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
