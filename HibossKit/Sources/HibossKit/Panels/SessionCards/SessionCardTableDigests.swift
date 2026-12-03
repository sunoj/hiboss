// Pure digests of a card's status table: checklist items and test-suite rows.
// The checklist parses its own status words; it never uses PanelRowStatus, which reads
// "blocked" as "needs you". Exports: ChecklistDigest, TestSuiteDigest and their rows.
// Dependencies: PanelFixture, PanelValue, PanelGlance.statusColumn.

import Foundation

public enum ChecklistItemStatus: String, Sendable {
    case blocked, inProgress, pending, done, other

    public init(word: String) {
        switch word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "blocked", "阻塞": self = .blocked
        case "in progress", "in_progress", "in-progress", "running", "active", "进行中": self = .inProgress
        case "pending", "todo", "to do", "not started", "待办", "未开始": self = .pending
        case "done", "complete", "completed", "完成", "已完成": self = .done
        default: self = .other
        }
    }

    /// The bar colour class: blocked reads as Signal on the bar, like the mockups.
    var rowStatus: PanelRowStatus {
        switch self {
        case .done: .done
        case .inProgress: .active
        case .blocked: .needsYou
        case .pending, .other: .other
        }
    }
}

public struct ChecklistItem: Equatable, Sendable {
    public let index: Int
    public let title: String
    /// The note, kept only for blocked items: it is usually the reason.
    public let note: String?
    public let status: ChecklistItemStatus
}

public struct ChecklistDigest: Equatable, Sendable {
    public let total: Int
    public let done: Int
    public let inProgress: Int
    public let blocked: Int
    public let pending: Int
    /// One status per item, in item order, for the segmented bar.
    public let rows: [PanelRowStatus]
    /// Every not-done item in slot order: blocked, then in progress, then pending.
    public let active: [ChecklistItem]
    /// The strip's order: in progress first, then blocked, then pending.
    public var stripActive: [ChecklistItem] {
        active.filter { $0.status == .inProgress } + active.filter { $0.status != .inProgress }
    }

    /// Active items beyond the first `slots`.
    public func hiddenCount(slots: Int) -> Int { max(0, active.count - slots) }

    public init(fixture: PanelFixture, state: PanelValue) {
        let table = StatusTable(fixture: fixture, state: state)
        let declared = fixture.summary?.checklistCompletion == true
        let taskItems = panelValue(at: "/task/items", in: state)?.array
        let itemRows = declared ? taskItems?.compactMap(\.object) ?? [] : table.rows
        let column = declared ? "status" : table.statusColumn ?? ""
        let items = itemRows.enumerated().map { index, row in
            let status = ChecklistItemStatus(word: row[column]?.string ?? "")
            let note = status == .blocked ? table.text(row, column: "note") : nil
            let title = declared ? row["title"]?.string : table.title(row)
            return ChecklistItem(index: index, title: title ?? "—", note: note, status: status)
        }
        func count(_ status: ChecklistItemStatus) -> Int { items.filter { $0.status == status }.count }
        total = items.count
        done = count(.done)
        inProgress = count(.inProgress)
        blocked = count(.blocked)
        pending = count(.pending)
        rows = items.map(\.status.rowStatus)
        active = [ChecklistItemStatus.blocked, .inProgress, .pending].flatMap { status in
            items.filter { $0.status == status }
        }
    }
}

public enum TestCaseStatus: String, Sendable {
    case passed, failed, running, pending

    init(word: String) {
        switch PanelRowStatus(word: word) {
        case .done: self = .passed
        case .failed: self = .failed
        case .active: self = .running
        case .needsYou, .other: self = .pending
        }
    }
}

public struct TestCaseRow: Equatable, Sendable {
    public let index: Int
    public let name: String
    public let status: TestCaseStatus
    public let duration: String?
}

public struct TestSuiteDigest: Equatable, Sendable {
    public let passed: Int
    public let failed: Int
    public let running: Int
    public let pending: Int
    public let total: Int
    /// One status per test row, for the row bar.
    public let rows: [PanelRowStatus]
    /// Failed tests first, then running ones, each in row order.
    public let attention: [TestCaseRow]

    public init(fixture: PanelFixture, state: PanelValue) {
        let table = StatusTable(fixture: fixture, state: state)
        let tests = table.rows.enumerated().map { index, row in
            TestCaseRow(index: index, name: table.title(row) ?? "—",
                        status: TestCaseStatus(word: row[table.statusColumn ?? ""]?.string ?? ""),
                        duration: table.text(row, column: "duration") ?? table.text(row, column: "time"))
        }
        let metrics = Self.countMetrics(fixture: fixture, state: state)
        func rowCount(_ status: TestCaseStatus) -> Int { tests.filter { $0.status == status }.count }
        passed = metrics["passed"] ?? rowCount(.passed)
        failed = metrics["failed"] ?? rowCount(.failed)
        running = metrics["running"] ?? rowCount(.running)
        total = metrics["total"] ?? tests.count
        pending = metrics["pending"]
            ?? (metrics["total"] != nil ? max(0, total - passed - failed - running) : rowCount(.pending))
        rows = tests.map { test in
            switch test.status {
            case .passed: .done
            case .failed: .failed
            case .running: .active
            case .pending: .other
            }
        }
        attention = tests.filter { $0.status == .failed } + tests.filter { $0.status == .running }
    }

    /// The fixture's own count metrics, keyed by their lowercased label ("passed", "total", …).
    private static func countMetrics(fixture: PanelFixture, state: PanelValue) -> [String: Int] {
        var counts: [String: Int] = [:]
        for element in PanelDashboardContent.orderedElements(in: fixture.spec) where element.type == "Metric" {
            guard let label = element.props["label"]?.string?.lowercased(),
                  ["passed", "failed", "running", "pending", "total"].contains(label) else { continue }
            let value = resolvedWebLeafDefinition(element.props, state: state)["value"]?.number
            if let value, value.isFinite, value >= 0 { counts[label] = Int(value) }
        }
        return counts
    }
}

/// The first table with a status column, resolved against the current state.
struct StatusTable {
    let statusColumn: String?
    let columns: [String]
    let rows: [[String: PanelValue]]

    init(fixture: PanelFixture, state: PanelValue) {
        let element = PanelDashboardContent.orderedElements(in: fixture.spec).first {
            $0.type == "Table" && PanelCardShape.hasStatusColumn($0)
        }
        let props = element.map { resolvedWebLeafDefinition($0.props, state: state) } ?? [:]
        let columnValues = props["columns"]?.array ?? []
        statusColumn = PanelGlance.statusColumn(columnValues)
        columns = columnValues.compactMap { $0.object?["id"]?.string }
        rows = (props["rows"]?.array ?? []).compactMap(\.object)
    }

    /// The row's name: the first text column that is not status, note or duration.
    func title(_ row: [String: PanelValue]) -> String? {
        let skipped: Set<String> = ["note", "duration", "time"]
        let column = columns.first { $0 != statusColumn && !skipped.contains($0.lowercased()) }
        return column.flatMap { text(row, column: $0) }
    }

    func text(_ row: [String: PanelValue], column: String) -> String? {
        let key = columns.first { $0.lowercased() == column.lowercased() } ?? column
        guard let value = row[key] else { return nil }
        let text = value.formattedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
