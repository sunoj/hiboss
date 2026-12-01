// What keeps a tracked-event form from saving, checked against the server's limits before the
// request: a name of 1–40 characters, at most 8 labels per list, labels of at most 40 characters,
// at least one row column, a short unit, at most 3 separators and a spec of at most 2 KiB.
// Exports TemplateDraftIssue and TemplateDraft.issues. Dependencies: TemplateDraft, kitL.

import Foundation

public enum TemplateDraftIssue: Hashable, Sendable {
    case nameMissing
    case nameTooLong
    case noColumns
    case tooManyLabels
    case labelTooLong(String)
    case unitTooLong
    case tooManySeparators
    case specTooLarge

    public var message: String {
        switch self {
        case .nameMissing: kitL("Give it a name.")
        case .nameTooLong: kitL("Use at most \(ChannelTemplateLimits.nameLength) characters for the name.")
        case .noColumns: kitL("Show at least one field in each row.")
        case .tooManyLabels: kitL("Pick at most \(ChannelTemplateLimits.labelsPerList) fields.")
        case let .labelTooLong(label): kitL("“\(label)” is longer than \(ChannelTemplateLimits.labelLength) characters.")
        case .unitTooLong: kitL("Use at most \(ChannelTemplateLimits.unitLength) characters for the unit.")
        case .tooManySeparators: kitL("Pick at most \(ChannelTemplateLimits.separators) separators.")
        case .specTooLarge: kitL("This tracked event is too large to save. Show fewer fields.")
        }
    }
}

extension TemplateDraft {
    /// Everything the server would reject, in form order; empty when the draft can be saved.
    public var issues: [TemplateDraftIssue] {
        let spec = spec
        var issues: [TemplateDraftIssue] = []
        if spec.name.isEmpty { issues.append(.nameMissing) }
        if spec.name.count > ChannelTemplateLimits.nameLength { issues.append(.nameTooLong) }
        let lists = [spec.match.fields, spec.identity, spec.columns, spec.title?.names ?? []]
        if lists.contains(where: { $0.count > ChannelTemplateLimits.labelsPerList }) { issues.append(.tooManyLabels) }
        if let long = labels.first(where: { $0.count > ChannelTemplateLimits.labelLength }) {
            issues.append(.labelTooLong(long))
        }
        if spec.columns.isEmpty { issues.append(.noColumns) }
        if (spec.value?.unit.count ?? 0) > ChannelTemplateLimits.unitLength { issues.append(.unitTooLong) }
        if separators.count > ChannelTemplateLimits.separators { issues.append(.tooManySeparators) }
        if spec.encodedSize > ChannelTemplateLimits.specBytes { issues.append(.specTooLarge) }
        return issues
    }

    public var isValid: Bool { issues.isEmpty }
}
