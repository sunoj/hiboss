// Projects checklist snapshots into the values consumed by native summary and detail views.
// Older checklist definitions identify their progress field through the shipped table and value bindings.
import Foundation

enum ChecklistCompletion {
    case fraction, count

    init?(spec: PanelSpec) {
        let elements = PanelDashboardContent.orderedElements(in: spec)
        let leaves = elements.filter { !["Stack", "Grid", "Section"].contains($0.type) }
        guard leaves.count == 2, let table = leaves.first(where: { $0.type == "Table" }),
              table.props["rows"] == nil,
              table.props["rowsBinding"]?.object?["$state"]?.string == "/task/items",
              table.props["columns"]?.array?.compactMap({ $0.object?["id"]?.string })
                == ["title", "status", "note"],
              let value = leaves.first(where: { $0.type != "Table" }),
              value.props["label"]?.string == "Completed" else { return nil }
        switch (value.type, value.props["value"]?.object?["$state"]?.string) {
        case ("Progress", "/task/fraction") where value.props["min"]?.number == 0 &&
            value.props["max"]?.number == 1: self = .fraction
        case ("Metric", "/task/progress"): self = .count
        default: return nil
        }
    }

    func project(_ task: PanelValue) -> PanelValue {
        guard var fields = task.object, let items = fields["items"]?.array else { return task }
        let done = items.filter { $0.object?["status"]?.string == "Done" }.count
        switch self {
        case .fraction: fields["fraction"] = items.isEmpty ? .null : .number(Double(done) / Double(items.count))
        case .count: fields["progress"] = .string("\(done)/\(items.count)")
        }
        return .object(fields)
    }
}
