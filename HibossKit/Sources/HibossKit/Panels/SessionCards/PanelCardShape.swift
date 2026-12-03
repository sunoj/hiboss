// The compact shape a session card takes, read from the panel's authored spec only.
// A card never changes shape while its data updates, because data is never consulted.
// Exports: PanelCardShape and PanelFixture.cardShape. Dependencies: PanelSpec, PanelGlance.

import Foundation

public enum PanelCardShape: String, CaseIterable, Sendable {
    /// A status table of items (Pending / In progress / Blocked / Done) and no metric grid.
    case checklist
    /// A status table of tests plus count metrics.
    case testSuite
    /// A `Progress` element with a real range.
    case progress
    /// A line or bar chart with an authored "of N" count.
    case series
    /// A stage and/or a chart with no denominator: never shows a percentage.
    case monitor
    /// Anything else, including forms: the glance headline and caption.
    case other

    public init(spec: PanelSpec) { self.init(spec: spec, declaredChecklist: false) }

    init(spec: PanelSpec, declaredChecklist: Bool) {
        let elements = PanelDashboardContent.orderedElements(in: spec)
        let types = Set(elements.map(\.type))
        guard types.isDisjoint(with: Self.inputTypes) else { self = .other; return }
        let hasMetric = types.contains("Metric")
        let hasStatusTable = elements.contains { $0.type == "Table" && Self.hasStatusColumn($0) }
        let hasChart = !types.isDisjoint(with: ["LineChart", "BarChart"])
        if hasStatusTable {
            self = hasMetric && !declaredChecklist && ChecklistCompletion(spec: spec) == nil ? .testSuite : .checklist
            return
        }
        if elements.contains(where: Self.isRangedProgress) { self = .progress; return }
        if hasChart, elements.contains(where: Self.isCountMetric) { self = .series; return }
        if hasChart || types.contains("Status") { self = types.contains("Progress") ? .other : .monitor; return }
        self = .other
    }

    /// Form components (the dashboard's input types) and buttons: a panel with them is a form.
    static let inputTypes: Set<String> = PanelDashboardContent.inputTypes.union(["Button"])

    static func hasStatusColumn(_ element: PanelElement) -> Bool {
        PanelGlance.statusColumn(element.props["columns"]?.array) != nil
    }

    /// A progress bar whose range is authored as numbers (`min` < `max`); a bare value has no denominator.
    static func isRangedProgress(_ element: PanelElement) -> Bool {
        guard element.type == "Progress", let low = element.props["min"]?.number,
              let high = element.props["max"]?.number else { return false }
        return low.isFinite && high.isFinite && high > low
    }

    /// A metric the producer authored as a count of a fixed total, e.g. unit "of 4".
    static func isCountMetric(_ element: PanelElement) -> Bool {
        element.type == "Metric" && countDenominator(element.props["unit"]?.string) != nil
    }

    /// The total in an "of N" unit, e.g. 4 for "of 4".
    static func countDenominator(_ unit: String?) -> Double? {
        guard let unit = unit?.trimmingCharacters(in: .whitespaces).lowercased(), unit.hasPrefix("of ") else {
            return nil
        }
        return Double(unit.dropFirst(3).trimmingCharacters(in: .whitespaces))
    }
}

extension PanelFixture {
    /// The session-card shape for this panel's spec.
    public var cardShape: PanelCardShape {
        PanelCardShape(spec: spec, declaredChecklist: summary?.checklistCompletion == true)
    }
}
