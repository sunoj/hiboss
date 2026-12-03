// A panel reduced to what a small tile can draw: one mini chart, one headline value and one caption.
// Exports: PanelGlance, PanelMiniChart and PanelRowStatus.
// Dependencies: PanelDashboardContent, PanelFixture and resolved panel state.

import Foundation

/// How one table row reads at a glance. Words are matched whole, never by substring, so
/// "完成后再做" or "done, to review" never count as finished. Unknown words stay `.other`.
public enum PanelRowStatus: Int, CaseIterable, Sendable {
    case done, failed, active, needsYou, other

    public init(word: String) {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self = Self.words.first { $0.value.contains(key) }?.key ?? .other
    }

    private static let words: [PanelRowStatus: Set<String>] = [
        .done: ["passed", "pass", "done", "complete", "completed", "success", "succeeded", "ok",
                "deployed", "merged", "shipped", "released", "fixed", "完成", "已完成", "通过",
                "已通过", "已合并", "已部署", "已上线", "已修复", "✓", "✅"],
        .failed: ["failed", "fail", "failing", "failure", "error", "errored", "broken", "失败", "出错", "❌"],
        .active: ["running", "active", "in progress", "in_progress", "working", "fixing",
                  "进行中", "运行中", "修复中", "测试中", "处理中", "开发中"],
        .needsYou: ["waiting on you", "needs you", "needs input", "needs review", "to review",
                    "done, to review", "blocked", "等你", "等你决定", "待确认", "待审核", "阻塞"]
    ]
}

public enum PanelMiniChart: Equatable, Sendable {
    /// A line or bar series; `nil` is a gap, never a zero.
    case series([Double?], isBar: Bool)
    /// A fraction with a real denominator, 0...1, and what it measures.
    case progress(Double, label: String)
    /// One status per table row, in row order.
    case rows([PanelRowStatus])
    /// A single observed quantity on a signed scale, with its unit.
    case measurement(Double, label: String, unit: String?)
    /// The known event times for a card without observed business values.
    case timeline(published: Date?, observed: Date?)
}

public struct PanelGlance: Equatable, Sendable {
    public let chart: PanelMiniChart?
    /// The first headline metric with its unit, e.g. "4 of 8".
    public let headline: String?
    /// What the headline counts, e.g. "Packages merged to main".
    public let headlineLabel: String?
    /// The current stage, or the panel's first text when it has nothing else to say.
    public let caption: String?

    public init(fixture: PanelFixture, state: PanelValue) {
        let content = PanelDashboardContent(fixture: fixture, state: state)
        let elements = PanelDashboardContent.orderedElements(in: fixture.spec)
        if let series = content.series, series.values.contains(where: { $0 != nil }) {
            chart = .series(series.values, isBar: series.isBar)
        } else if let progress = content.progress {
            chart = .progress(progress.fraction, label: progress.label)
        } else if let rows = Self.rowStatuses(elements, state: state), rows.contains(where: { $0 != .other }) {
            // A strip of only unrecognised words would read as "nothing done"; the caption says more.
            chart = .rows(rows)
        } else {
            chart = Self.measurement(elements, state: state)
        }
        headline = content.metrics.first.map { metric in
            [metric.displayValue(in: state), metric.unit].compactMap { $0 }.joined(separator: " ")
        }
        headlineLabel = content.metrics.first?.label
        caption = content.stage ?? Self.firstText(elements, state: state)
    }

    static func measurement(_ elements: [PanelElement], state: PanelValue) -> PanelMiniChart? {
        for element in elements where element.type == "Metric" {
            let props = resolvedWebLeafDefinition(element.props, state: state)
            if let value = props["value"]?.number, value.isFinite {
                return .measurement(value, label: props["label"]?.string ?? kitL("Metric"), unit: props["unit"]?.string)
            }
        }
        return nil
    }

    /// Row statuses from the first table that has a status column.
    static func rowStatuses(_ elements: [PanelElement], state: PanelValue) -> [PanelRowStatus]? {
        for element in elements where element.type == "Table" {
            let props = resolvedWebLeafDefinition(element.props, state: state)
            guard let column = statusColumn(props["columns"]?.array) else { continue }
            let rows = props["rows"]?.array ?? []
            return rows.map { PanelRowStatus(word: $0.object?[column]?.string ?? "") }
        }
        return nil
    }

    static func statusColumn(_ columns: [PanelValue]?) -> String? {
        let names: Set<String> = ["status", "state", "result", "状态", "结果"]
        return columns?.lazy.compactMap { column -> String? in
            guard let id = column.object?["id"]?.string else { return nil }
            let label = column.object?["label"]?.string?.lowercased() ?? ""
            return names.contains(id.lowercased()) || names.contains(label) ? id : nil
        }.first
    }

    private static func firstText(_ elements: [PanelElement], state: PanelValue) -> String? {
        for element in elements where element.type == "Text" {
            let props = resolvedWebLeafDefinition(element.props, state: state)
            if let text = props["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty { return text }
        }
        return nil
    }
}

extension PanelRowStatus {
    /// Count per status, in display order, skipping empty ones.
    public static func counts(_ rows: [PanelRowStatus]) -> [(PanelRowStatus, Int)] {
        allCases.compactMap { status in
            let count = rows.filter { $0 == status }.count
            return count > 0 ? (status, count) : nil
        }
    }
}
