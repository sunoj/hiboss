// Pure display models for Table, LineChart and BarChart, built from resolved element props.
// Exports: resolvedElementProps, PanelTableModel, PanelChartModel and PanelChartSample.
// Dependencies: PanelValue and panelValue(at:in:); no SwiftUI.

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
    struct Column: Equatable {
        let id: String
        let label: String
        /// Every filled cell is a number: the column aligns right with tabular digits.
        let isNumeric: Bool
    }

    static let missing = "—"
    let label: String
    let columns: [Column]
    let rows: [[String]]

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Table")
        let definitions = (props["columns"]?.array ?? []).compactMap(\.object)
        // Rows come from producer state: anything that is not an object is skipped.
        let records = (props["rows"]?.array ?? []).compactMap(\.object)
        let columns: [Column] = definitions.compactMap { column in
            guard let id = column["id"]?.string else { return nil }
            let filled = records.compactMap { $0[id] }.filter { $0 != .null }
            return Column(id: id, label: column["label"]?.string ?? id,
                isNumeric: !filled.isEmpty && filled.allSatisfy { $0.number != nil })
        }
        self.columns = columns
        rows = records.map { record in
            columns.map { column in
                guard let value = record[column.id], value != .null else { return Self.missing }
                let text = value.formattedText
                return text.isEmpty ? Self.missing : text
            }
        }
    }
}

struct PanelChartSample: Equatable, Identifiable {
    let id: Int
    let value: Double
    /// Samples share a segment until a gap; a line never bridges a gap.
    let segment: Int
}

struct PanelChartModel: Equatable {
    enum Kind: Equatable { case line, bar }

    let kind: Kind
    let label: String?
    let unit: String?
    let values: [Double?]

    init(kind: Kind, props: [String: PanelValue]) {
        self.kind = kind
        label = props["label"]?.string
        unit = props["unit"]?.string
        values = Self.series(props["values"])
    }

    /// A null, or anything that is not a finite number, is a gap: never a zero.
    static func series(_ value: PanelValue?) -> [Double?] {
        (value?.array ?? []).map { $0.number.flatMap { $0.isFinite ? $0 : nil } }
    }

    static func samples(_ values: [Double?]) -> [PanelChartSample] {
        var segment = 0
        return values.enumerated().compactMap { index, value in
            guard let value else { segment += 1; return nil }
            return PanelChartSample(id: index, value: value, segment: segment)
        }
    }

    var samples: [PanelChartSample] { Self.samples(values) }
    var sampleCount: Int { values.count { $0 != nil } }
    var gapCount: Int { values.count - sampleCount }
    var last: Double? { values.last { $0 != nil } ?? nil }

    /// What the chart says about its data: how many samples, and how many gaps.
    var countText: String {
        gapCount == 0 ? kitL("Samples: \(sampleCount)") : kitL("Samples: \(sampleCount) · gaps: \(gapCount)")
    }

    /// The vertical range: bars start at zero; a line spans its data with a little headroom.
    var domain: ClosedRange<Double> {
        let numbers = values.compactMap { $0 }
        let low = numbers.min() ?? 0, high = numbers.max() ?? 1
        if kind == .bar { return min(0, low)...max(high, min(0, low) + 1) }
        let pad = max((high - low) * 0.15, abs(high) * 0.05, 0.5)
        // Counts and sizes never go below zero, so neither does their axis.
        return (low >= 0 ? max(0, low - pad) : low - pad)...(high + pad)
    }
}
