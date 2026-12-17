// Native Table in a hairline figure: small uppercase headers, a key column that never wraps,
// numbers right-aligned with tabular digits, status words as toned pills with a muted detail
// line, and a muted row when its status is muted. On a compact iPhone a table of four or more
// columns scrolls sideways; elsewhere long text wraps.
// Exports: PanelNativeTable inside HibossKit.
// Dependencies: SwiftUI, PanelTableModel and PanelDisplayStyle.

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
        VStack(alignment: .leading, spacing: 12) {
            PanelCaption(title: model.label,
                         note: model.rows.isEmpty ? nil : kitL("Rows: \(model.rows.count)"))
            if model.rows.isEmpty {
                Text(kitL("No rows yet")).font(PanelStyle.caption).foregroundStyle(.secondary)
            } else if scrolls {
                ScrollView(.horizontal) { grid(cellWidth: 220) }
            } else {
                grid(cellWidth: nil)
            }
        }
        .panelFigure(vertical: 14, horizontal: 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.label)
    }

    private func grid(cellWidth: CGFloat?) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(model.columns.enumerated()), id: \.offset) { _, column in
                    Text(verbatim: column.label.uppercased())
                        .font(PanelStyle.header).tracking(0.3).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.bottom, 8)
                        .gridColumnAlignment(column.isNumeric ? .trailing : .leading)
                }
            }
            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                Divider().overlay(PanelStyle.hairline).gridCellUnsizedAxes(.horizontal)
                GridRow(alignment: .top) {
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { index, cell in
                        PanelTableCell(cell: cell, column: model.columns[index], rowMuted: row.isMuted,
                                       width: cellWidth)
                            .padding(.vertical, 9)
                    }
                }
            }
        }
    }
}

private struct PanelTableCell: View {
    let cell: PanelTableModel.Cell
    let column: PanelTableModel.Column
    let rowMuted: Bool
    let width: CGFloat?

    var body: some View {
        VStack(alignment: column.isNumeric ? .trailing : .leading, spacing: 4) {
            content
            if let detail = cell.detail {
                Text(verbatim: detail).font(PanelStyle.caption).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        // Text and status columns take the width left over, so the table fills its figure.
        .frame(maxWidth: column.kind == .key || column.isNumeric ? nil : width ?? .infinity,
               alignment: column.isNumeric ? .trailing : .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch column.kind {
        case .key:
            Text(verbatim: cell.text).font(PanelStyle.cell.weight(.semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(rowMuted || cell.isMissing ? .secondary : .primary)
        case .number:
            Text(verbatim: cell.text).font(PanelStyle.cell.monospacedDigit()).lineLimit(1)
                .foregroundStyle(cell.isMissing || rowMuted ? .secondary : .primary)
        case .status:
            if let tone = cell.tone {
                Text(verbatim: Self.capitalized(cell.text)).font(PanelStyle.pill).lineLimit(1)
                    .foregroundStyle(tone.text)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(tone.fill, in: Capsule())
            } else {
                Text(verbatim: cell.text).font(PanelStyle.cell).foregroundStyle(.secondary)
            }
        case .text:
            Text(verbatim: cell.text).font(PanelStyle.cell).lineLimit(3)
                .foregroundStyle(cell.isMissing || rowMuted ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A status word reads as a label: "idle" shows as "Idle".
    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
