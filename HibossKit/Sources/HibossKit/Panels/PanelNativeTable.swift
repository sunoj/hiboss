// Native Table display: the first column names the row and never wraps; numbers align right;
// on a compact iPhone a table of four or more columns scrolls sideways; elsewhere long text wraps.
// Exports: PanelNativeTable inside HibossKit.
// Dependencies: SwiftUI and PanelTableModel.

import SwiftUI

struct PanelNativeTable: View {
    let model: PanelTableModel
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var scrolls: Bool { sizeClass == .compact && model.columns.count >= 4 }
    #else
    private let scrolls = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: model.label).font(.subheadline.weight(.semibold))
            if model.rows.isEmpty {
                Text(kitL("No rows yet")).font(.callout).foregroundStyle(.secondary)
            } else if scrolls {
                ScrollView(.horizontal) { grid(cellWidth: 220) }
            } else {
                grid(cellWidth: nil)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.label)
    }

    private func grid(cellWidth: CGFloat?) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
            GridRow {
                ForEach(Array(model.columns.enumerated()), id: \.offset) { index, column in
                    Text(verbatim: column.label)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .gridColumnAlignment(column.isNumeric && index > 0 ? .trailing : .leading)
                }
            }
            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { index, text in
                        cell(text, column: model.columns[index], isKey: index == 0, width: cellWidth)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ text: String, column: PanelTableModel.Column, isKey: Bool, width: CGFloat?)
        -> some View {
        let missing = text == PanelTableModel.missing
        if isKey {
            Text(verbatim: text).font(.callout.weight(.semibold)).lineLimit(1).fixedSize()
        } else if column.isNumeric {
            Text(verbatim: text).font(.callout.monospacedDigit()).lineLimit(1)
                .foregroundStyle(missing ? .secondary : .primary)
        } else {
            Text(verbatim: text).font(.callout).lineLimit(3)
                .foregroundStyle(missing ? .secondary : .primary)
                .frame(maxWidth: width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
