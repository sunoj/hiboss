// The tracked-event form as a pure value: name, the number to total (unit, decimals), the fields
// that identify one event, the split-by field, the row columns in order and named title parts.
// Every choice is limited to labels the message shape contains (its fields plus named title
// parts); removing a label drops it from every role. `spec` builds what the server stores.
// Exports TemplateDraft. Dependencies: Foundation, TemplateSpec, TemplateExample, TemplateNumber.

import Foundation

public struct TemplateDraft: Equatable, Sendable {
    public var name: String
    /// The literal title prefix; fixed by the shape (shortening it is out of scope here).
    public let titlePrefix: String
    /// The shape's field labels, normalized; all must be present for a message to match.
    public let fields: [String]
    /// Recent matching messages, newest first: the sentences' sample and the preview rows.
    public let examples: [TemplateExample]
    public private(set) var total: String?
    public var unit: String
    public var decimals: Int {
        didSet { decimals = min(max(decimals, ChannelTemplateLimits.decimals.lowerBound),
                                ChannelTemplateLimits.decimals.upperBound) }
    }
    public private(set) var identity: [String]
    public private(set) var splitBy: String?
    public private(set) var columns: [String]
    public private(set) var separators: [String]
    /// One name per title part of the latest example; `_` ignores the part.
    public private(set) var partNames: [String]

    /// The form for an existing template or a suggestion.
    public init(spec: TemplateSpec, examples: [TemplateExample] = []) {
        name = spec.name
        titlePrefix = spec.match.titlePrefix
        fields = Self.unique(spec.match.fields.map(TemplateLabel.normalized))
        self.examples = examples
        total = spec.value.map { TemplateLabel.normalized($0.field) }
        unit = spec.value?.unit ?? ""
        decimals = min(max(spec.value?.decimals ?? 0, 0), ChannelTemplateLimits.decimals.upperBound)
        identity = spec.identity.map(TemplateLabel.normalized)
        splitBy = spec.series.map(TemplateLabel.normalized)
        columns = spec.columns.map(TemplateLabel.normalized)
        separators = Array((spec.title?.separators ?? []).prefix(ChannelTemplateLimits.separators))
        partNames = spec.title?.names.map { $0 == TemplateSpec.Title.ignored ? $0 : TemplateLabel.normalized($0) } ?? []
        fitPartNames()
    }

    /// "Write one by hand" from a recent shape: the name is empty and every role is None; each row
    /// shows the shape's fields until the boss picks.
    public init(shape: TemplateShape, examples: [TemplateExample] = []) {
        let labels = Array(Self.unique(shape.labels.map(TemplateLabel.normalized))
            .prefix(ChannelTemplateLimits.labelsPerList))
        let spec = TemplateSpec(name: "", match: .init(titlePrefix: shape.titlePrefix, fields: labels),
                                columns: labels)
        self.init(spec: spec, examples: examples.isEmpty ? [shape.example] : examples)
    }

    // MARK: Labels

    /// Title parts given a name, in title order.
    public var namedParts: [String] {
        Self.unique(partNames.filter { $0 != TemplateSpec.Title.ignored })
    }

    /// Everything a role may use: the shape's fields, then named title parts that are not fields.
    public var labels: [String] {
        fields + namedParts.filter { !fields.contains($0) }
    }

    /// Named title parts that are also fields: the field wins when both exist.
    public var partsShadowedByFields: [String] {
        namedParts.filter { fields.contains($0) }
    }

    // MARK: Roles

    /// Total `label`, or only count with nil. A newly chosen number guesses unit and decimals from
    /// the latest example ("$49.00" → "$", 2) when the boss has not set a unit.
    public mutating func setTotal(_ label: String?) {
        guard let label else {
            total = nil
            return
        }
        let key = TemplateLabel.normalized(label)
        guard labels.contains(key), key != total else { return }
        total = key
        if unit.isEmpty, let sample = value(of: key, in: examples.first),
           let guess = TemplateNumber.format(of: sample) {
            unit = guess.unit
            decimals = guess.decimals
        }
    }

    public mutating func toggleIdentity(_ label: String) {
        let key = TemplateLabel.normalized(label)
        guard labels.contains(key) else { return }
        if identity.contains(key) {
            identity.removeAll { $0 == key }
        } else if identity.count < ChannelTemplateLimits.labelsPerList {
            identity = labels.filter { identity.contains($0) || $0 == key }
        }
    }

    public mutating func setSplit(_ label: String?) {
        guard let label else {
            splitBy = nil
            return
        }
        let key = TemplateLabel.normalized(label)
        if labels.contains(key) { splitBy = key }
    }

    /// Shows or hides a column; a shown column joins at the end, up to 8.
    public mutating func setColumn(_ label: String, shown: Bool) {
        let key = TemplateLabel.normalized(label)
        guard labels.contains(key) else { return }
        if !shown {
            columns.removeAll { $0 == key }
        } else if !columns.contains(key), columns.count < ChannelTemplateLimits.labelsPerList {
            columns.append(key)
        }
    }

    public mutating func moveColumns(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().filter(columns.indices.contains).map { columns[$0] }
        let before = source.filter { $0 < destination }.count
        var rest = columns.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: min(max(destination - before, 0), rest.count))
        columns = rest
    }

    /// Moves a column one place up (-1) or down (+1): the accessibility alternative to dragging.
    public mutating func moveColumn(_ label: String, by offset: Int) {
        guard let index = columns.firstIndex(of: TemplateLabel.normalized(label)) else { return }
        let target = index + offset
        guard columns.indices.contains(target) else { return }
        columns.swapAt(index, target)
    }

    // MARK: Title parts

    /// Adds or removes a separator (up to 3); the parts are re-read from the latest title.
    public mutating func toggleSeparator(_ separator: String) {
        if let index = separators.firstIndex(of: separator) {
            separators.remove(at: index)
        } else if separators.count < ChannelTemplateLimits.separators {
            separators.append(separator)
        }
        fitPartNames()
    }

    /// The names part `index` may take: the shape's fields, or a name of its own ("title part 2")
    /// for a value the sender writes only in the title. Nothing is typed by hand.
    public func nameOptions(forPart index: Int) -> [String] {
        fields + [TemplateLabel.normalized(kitL("title part \(index + 1)"))]
    }

    /// Names title part `index`, or ignores it with nil.
    public mutating func setPartName(_ index: Int, to label: String?) {
        guard partNames.indices.contains(index) else { return }
        let key = label.map(TemplateLabel.normalized) ?? TemplateSpec.Title.ignored
        if key != TemplateSpec.Title.ignored, partNames.contains(key) { return }
        partNames[index] = key.isEmpty ? TemplateSpec.Title.ignored : key
        prune()
    }

    /// The title parts the form names: those of the latest example under the current separators.
    public var partCount: Int { partNames.count }

    private mutating func fitPartNames() {
        guard !separators.isEmpty else {
            partNames = []
            prune()
            return
        }
        let count = TemplateTitle.parts(of: examples.first?.title ?? "", separators: separators).count
        let wanted = max(count, partNames.lastIndex { $0 != TemplateSpec.Title.ignored }.map { $0 + 1 } ?? 0)
        if partNames.count > wanted { partNames.removeLast(partNames.count - wanted) }
        partNames += Array(repeating: TemplateSpec.Title.ignored, count: max(0, wanted - partNames.count))
        prune()
    }

    /// Drops every role that refers to a label the shape no longer offers.
    private mutating func prune() {
        let known = Set(labels)
        if let total, !known.contains(total) { self.total = nil }
        if let splitBy, !known.contains(splitBy) { self.splitBy = nil }
        identity = identity.filter(known.contains)
        columns = columns.filter(known.contains)
    }

    // MARK: Values

    /// A label's value in one message: the field when present (the field wins), else the title part.
    public func value(of label: String, in example: TemplateExample?) -> String? {
        guard let example else { return nil }
        let key = TemplateLabel.normalized(label)
        if let field = example.field(key) { return field }
        guard let index = partNames.firstIndex(of: key) else { return nil }
        let parts = TemplateTitle.parts(of: example.title, separators: separators)
        return parts.indices.contains(index) ? parts[index] : nil
    }

    /// True when a message has the title prefix and every field of the shape.
    public func matches(_ example: TemplateExample) -> Bool {
        example.title.hasPrefix(titlePrefix) && Set(example.labels).isSuperset(of: fields)
    }

    // MARK: Spec

    /// The spec the server stores; check `issues` first.
    public var spec: TemplateSpec {
        var names = partNames
        while names.last == TemplateSpec.Title.ignored { names.removeLast() }
        let title = names.isEmpty ? nil : TemplateSpec.Title(separators: separators, names: names)
        let value = total.map {
            TemplateSpec.Value(field: $0, unit: unit.trimmingCharacters(in: .whitespaces), decimals: decimals)
        }
        return TemplateSpec(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            match: .init(titlePrefix: titlePrefix, fields: fields), title: title,
                            identity: identity, series: splitBy, value: value, columns: columns)
    }

    static func unique(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        return labels.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
