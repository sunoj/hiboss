// Binding resolution and the Table display model, built from resolved element props.
// Exports: resolvedElementProps and PanelTableModel. Charts and distributions: PanelChartModels.swift.
// Dependencies: PanelValue, panelValue(at:in:) and PanelTone.

import Foundation

/// Replaces every `{"$state": path}` with the value it names, so a display reads plain values.
/// A Table binds its live rows through `rowsBinding`; a bound array becomes `rows`, and literal
/// rows keep precedence.
func resolvedElementProps(_ props: [String: PanelValue], state: PanelValue) -> [String: PanelValue] {
    var resolved = props.mapValues { resolvedElementValue($0, state: state) }
    if resolved["rows"]?.array == nil, let rows = resolved["rowsBinding"]?.array {
        resolved["rows"] = .array(rows)
    }
    resolved["rowsBinding"] = nil
    return resolved
}

private func resolvedElementValue(_ value: PanelValue, state: PanelValue) -> PanelValue {
    switch value {
    case let .object(object):
        if object.count == 1, let path = object["$state"]?.string {
            return panelValue(at: path, in: state) ?? .null
        }
        return .object(object.mapValues { resolvedElementValue($0, state: state) })
    case let .array(values):
        return .array(values.map { resolvedElementValue($0, state: state) })
    default:
        return value
    }
}

struct PanelTableModel: Equatable {
    /// What a column holds (catalog v3 `kind`); without one, the first column is the key and a
    /// column whose filled cells are all numbers is a number.
    enum Kind: String, Equatable { case key, text, number, status }

    struct Column: Equatable {
        let id: String
        let label: String
        let kind: Kind
        let tones: [String: PanelTone]
        let detail: String?
        var isNumeric: Bool { kind == .number }
    }

    struct Cell: Equatable {
        let text: String
        let detail: String?
        /// Set for a status cell: a word the column does not name is muted.
        let tone: PanelTone?
        var isMissing: Bool { text == PanelTableModel.missing }
    }

    struct Row: Equatable {
        let cells: [Cell]
        /// A row whose status is muted (offline, say) draws its key muted too.
        var isMuted: Bool { cells.contains { $0.tone == .muted } }
    }

    static let missing = "—"
    let label: String
    let columns: [Column]
    let rows: [Row]
    var texts: [[String]] { rows.map { $0.cells.map(\.text) } }

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Table")
        // Rows come from producer state: anything that is not an object is skipped.
        let records = (props["rows"]?.array ?? []).compactMap(\.object)
        let definitions = (props["columns"]?.array ?? []).compactMap(\.object)
        let columns = definitions.enumerated().compactMap { index, definition in
            Self.column(definition, index: index, records: records)
        }
        self.columns = columns
        rows = records.map { record in Row(cells: columns.map { Self.cell(record, column: $0) }) }
    }

    private static func column(_ definition: [String: PanelValue], index: Int,
                               records: [[String: PanelValue]]) -> Column? {
        guard let id = definition["id"]?.string else { return nil }
        let filled = records.compactMap { $0[id] }.filter { text(of: $0) != nil }
        let inferred: Kind = index == 0 ? .key
            : !filled.isEmpty && filled.allSatisfy({ $0.number != nil }) ? .number : .text
        let tones = (definition["tones"]?.object ?? [:]).compactMapValues { $0.string.flatMap { PanelTone(rawValue: $0) } }
        return Column(id: id, label: definition["label"]?.string ?? id,
                      kind: definition["kind"]?.string.flatMap { Kind(rawValue: $0) } ?? inferred,
                      tones: tones, detail: definition["detail"]?.string)
    }

    private static func cell(_ record: [String: PanelValue], column: Column) -> Cell {
        let text = record[column.id].flatMap(text(of:)) ?? missing
        let detail = column.detail.flatMap { record[$0] }.flatMap(text(of:))
        let tone: PanelTone? = column.kind == .status && text != missing ? column.tones[text] ?? .muted : nil
        return Cell(text: text, detail: detail, tone: tone)
    }

    /// A cell's words; a null, an empty string or a dash is missing and shows as one dash.
    private static func text(of value: PanelValue) -> String? {
        guard value != .null else { return nil }
        let text = value.formattedText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || text == missing || text == "-" ? nil : text
    }
}
