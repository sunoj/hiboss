// The live preview of a tracked event: the chart header (hero total or count, its caption, the
// event count) and one grouped row "3 × Deploys" built from the latest matching examples with the
// chosen columns, in order. Pure, so both apps draw the same numbers.
// Exports TemplatePreview and TemplateDraft.preview. Dependencies: TemplateDraft, RecordFormat,
// TemplateNumber, BotRecordColumn, kitL.

import Foundation

public struct TemplatePreview: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: Int
        /// The chosen columns in order; a missing value reads as an empty string.
        public let columns: [BotRecordColumn]
        /// The split-by value, drawn as a tag.
        public let tag: String?
        public let time: Date?
    }

    /// The 24-hour total ("131 s"), or the count for a template that only counts.
    public let hero: String
    /// "Total duration", or "3 deploys" when counting only.
    public let caption: String
    /// "3 deploys", or "counts only".
    public let count: String
    /// "3 × Deploys".
    public let title: String
    /// The group total, when the template has a number.
    public let total: String?
    public let rows: [Row]

    public var accessibilityLabel: String {
        let header = total.map { kitL("\(title), total \($0)") } ?? title
        return kitL("Preview: \(header)")
    }
}

extension TemplateDraft {
    /// The name the chart and the rows use; "Tracked event" until the boss names it.
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kitL("Tracked event") : trimmed
    }

    /// The examples this draft matches, newest first, at most `limit`.
    public func previewExamples(limit: Int = 3) -> [TemplateExample] {
        Array(examples.filter(matches).prefix(limit))
    }

    public func preview(limit: Int = 3) -> TemplatePreview {
        let shown = previewExamples(limit: limit)
        let rows = shown.enumerated().map { index, example in
            TemplatePreview.Row(
                id: index,
                columns: columns.map { BotRecordColumn(name: $0, value: value(of: $0, in: example) ?? "") },
                tag: splitBy.flatMap { value(of: $0, in: example) }, time: example.time)
        }
        let count = RecordFormat.count(shown.count, displayName)
        let title = RecordFormat.times(shown.count, displayName)
        guard let total else {
            return TemplatePreview(hero: shown.count.formatted(), caption: count, count: kitL("counts only"),
                                   title: title, total: nil, rows: rows)
        }
        let units = shown.compactMap { value(of: total, in: $0).flatMap { TemplateNumber.units(of: $0, decimals: decimals) } }
        let sum = RecordFormat.value(units: units.reduce(0, +), unit: unit, decimals: decimals)
        return TemplatePreview(hero: sum, caption: kitL("Total \(total)"), count: count, title: title,
                               total: sum, rows: rows)
    }
}
