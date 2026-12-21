// Catalog v4 display models: Steps, Timeline and Compare read from resolved props, per
// docs/live-panels/catalog-v4.md. Pure values, so the rules are tested without drawing.
// Exports: PanelStepsModel, PanelTimelineModel, PanelCompareModel and PanelAgentMark inside HibossKit.
// Dependencies: Foundation, PanelValue, PanelTone and panelDate.

import Foundation

struct PanelStepsModel: Equatable {
    enum Status: String, Equatable { case pending = "Pending", active = "In progress", blocked = "Blocked", done = "Done" }

    struct Step: Equatable, Identifiable {
        let id: Int
        let title: String
        let status: Status
        let note: String?
        let agent: String?
        let activity: String?
        let retries: Int
    }

    let label: String
    let steps: [Step]
    let startedAt: Date?
    let endedAt: Date?

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Steps")
        steps = (props["items"]?.array ?? []).compactMap(\.object).enumerated().map { index, row in
            let status = row["status"]?.string.flatMap(Status.init(rawValue:)) ?? .pending
            return Step(id: index, title: row["title"]?.string ?? "—", status: status,
                        note: Self.text(row["note"]),
                        agent: Self.text(row["agent"]),
                        activity: status == .active ? Self.text(row["activity"]) : nil,
                        retries: max(0, Int(row["retries"]?.number ?? 0)))
        }
        startedAt = panelDate(props["startedAt"]?.string)
        endedAt = panelDate(props["endedAt"]?.string)
    }

    var doneCount: Int { steps.filter { $0.status == .done }.count }
    var active: Step? { steps.first { $0.status == .active } }

    /// Each agent once, in step order.
    var agents: [String] {
        steps.compactMap(\.agent).reduce(into: []) { list, agent in if !list.contains(agent) { list.append(agent) } }
    }

    /// Seconds from start to end, or to `now` while the task runs; nil without a start.
    func runtime(now: Date) -> TimeInterval? {
        guard let startedAt else { return nil }
        return max(0, (endedAt ?? now).timeIntervalSince(startedAt))
    }

    private static func text(_ value: PanelValue?) -> String? {
        guard let text = value?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

struct PanelTimelineModel: Equatable {
    struct Event: Equatable, Identifiable {
        let id: Int
        let at: Date?
        let label: String
        let detail: String?
        let tone: PanelTone
    }

    let label: String
    /// Newest first; events without a parseable time go last, in the order given.
    let events: [Event]
    let hidden: Int

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Timeline")
        let all = (props["events"]?.array ?? []).compactMap(\.object).enumerated().map { index, row in
            Event(id: index, at: panelDate(row["at"]?.string), label: row["label"]?.string ?? "—",
                  detail: row["detail"]?.string, tone: PanelTone(row["tone"]?.string, fallback: .muted))
        }
        let sorted = all.sorted { lhs, rhs in
            switch (lhs.at, rhs.at) {
            case let (left?, right?): return left == right ? lhs.id < rhs.id : left > right
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.id < rhs.id
            }
        }
        let limit = min(50, max(1, Int(props["limit"]?.number ?? 20)))
        events = Array(sorted.prefix(limit))
        hidden = max(0, sorted.count - limit)
    }
}

struct PanelCompareModel: Equatable {
    struct Option: Equatable, Identifiable { let id: String; let label: String }
    struct Cell: Equatable { let text: String; let best: Bool }
    struct Row: Equatable, Identifiable { let id: Int; let label: String; let cells: [Cell] }

    let label: String
    let options: [Option]
    let rows: [Row]
    let recommended: (label: String, reason: String)?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.label == rhs.label && lhs.options == rhs.options && lhs.rows == rhs.rows
            && lhs.recommended?.label == rhs.recommended?.label && lhs.recommended?.reason == rhs.recommended?.reason
    }

    init(props: [String: PanelValue]) {
        label = props["label"]?.string ?? kitL("Compare")
        let options = (props["options"]?.array ?? []).compactMap(\.object).prefix(3).compactMap { item -> Option? in
            guard let id = item["id"]?.string else { return nil }
            return Option(id: id, label: item["label"]?.string ?? id)
        }
        self.options = options
        rows = (props["rows"]?.array ?? []).compactMap(\.object).enumerated().map { index, row in
            Self.row(row, index: index, options: options)
        }
        let recommend = props["recommend"]?.object
        let chosen = options.first { $0.id == recommend?["id"]?.string }
        recommended = chosen.map { ($0.label, recommend?["reason"]?.string ?? "") }
    }

    private static func row(_ row: [String: PanelValue], index: Int, options: [Option]) -> Row {
        let values = row["values"]?.object ?? [:]
        let unit = row["unit"]?.string.map { " " + $0 } ?? ""
        let numbers = options.compactMap { values[$0.id]?.number }
        let best: Double? = switch row["better"]?.string {
        case "higher": numbers.max()
        case "lower": numbers.min()
        default: nil
        }
        let cells = options.map { option -> Cell in
            guard let value = values[option.id], value != .null else { return Cell(text: "—", best: false) }
            let text = value.number.map { $0.formatted() + unit } ?? value.formattedText
            return Cell(text: text, best: best != nil && value.number == best && numbers.count > 1)
        }
        return Row(id: index, label: row["label"]?.string ?? "—", cells: cells)
    }
}

/// A runtime's colour and initial; unknown runtimes get a neutral monogram.
struct PanelAgentMark: Equatable {
    let name: String
    let initial: String
    let tone: PanelTone?

    init(_ name: String) {
        self.name = name
        let key = name.lowercased()
        // Codex takes X so it never shares Claude's C.
        initial = key.hasPrefix("codex") ? "X" : String(name.first.map { Character($0.uppercased()) } ?? "?")
        tone = key.hasPrefix("claude") ? .warning : key.hasPrefix("gemini") ? .active
            : key.hasPrefix("codex") ? .muted : nil
    }
}
