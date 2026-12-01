// The plain sentences a tracked event reads as, generated from the draft (or a stored spec):
// what it matches, what it adds up (with a sample in the chosen format), what counts once, the
// split and the row columns. Labels, the noun and the sample are marked for emphasis.
// Exports TemplateSentence, TemplateDraft.sentences/noun and TemplateSpec.sentences.
// Dependencies: Foundation, TemplateDraft, RecordFormat, TemplateNumber, kitL.

import Foundation

public struct TemplateSentence: Hashable, Sendable, Identifiable {
    public let text: String
    /// Parts of `text` to draw in bold, in order of appearance.
    public let emphasis: [String]
    public var id: String { text }

    public init(_ text: String, emphasis: [String] = []) {
        self.text = text
        self.emphasis = emphasis.filter { !$0.isEmpty }
    }

    /// The sentence with each emphasized part bold (searched left to right).
    public var attributed: AttributedString {
        var result = AttributedString(text)
        var start = result.startIndex
        for part in emphasis {
            guard let range = result[start...].range(of: part) else { continue }
            result[range].inlinePresentationIntent = .stronglyEmphasized
            start = range.upperBound
        }
        return result
    }
}

extension TemplateDraft {
    /// One event, lower case and singular: "deploy" for "Deploys"; "event" when the name is not
    /// an English plural.
    public var noun: String {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard name.count > 1, name.hasSuffix("s"), name.allSatisfy(\.isASCII) else { return kitL("event") }
        return String(name.dropLast())
    }

    public var sentences: [TemplateSentence] {
        [matchSentence, valueSentence, identitySentence, splitSentence, columnsSentence]
    }

    /// The total's latest example in the chosen format ("42 s"), or zero when no example has it.
    public var formattedSample: String {
        guard let total else { return "" }
        let units = value(of: total, in: latestMatch).flatMap { TemplateNumber.units(of: $0, decimals: decimals) }
        return RecordFormat.value(units: units ?? 0, unit: unit, decimals: decimals)
    }

    /// The newest example this draft matches; the newest example when none does.
    public var latestMatch: TemplateExample? { examples.first(where: matches) ?? examples.first }

    private var matchSentence: TemplateSentence {
        let longer = examples.contains { $0.title.count > titlePrefix.count && $0.title.hasPrefix(titlePrefix) }
        let shown = longer ? "\(titlePrefix) …" : titlePrefix
        guard !fields.isEmpty else {
            return TemplateSentence(kitL("Every message titled “\(shown)” is one \(noun)."), emphasis: [noun])
        }
        let list = fields.formatted(.list(type: .and))
        return TemplateSentence(kitL("Every message titled “\(shown)” with the fields \(list) is one \(noun)."),
                                emphasis: [noun])
    }

    private var valueSentence: TemplateSentence {
        guard let total else { return TemplateSentence(kitL("Count them; there is no number to add up.")) }
        let sample = formattedSample
        let unit = unit.trimmingCharacters(in: .whitespaces)
        let text: String = switch (unit.isEmpty, decimals == 0) {
        case (false, true): kitL("Add up \(total), shown in \(unit) with no decimals: \(sample).")
        case (false, false): kitL("Add up \(total), shown in \(unit) with \(decimals) decimals: \(sample).")
        case (true, true): kitL("Add up \(total) with no decimals: \(sample).")
        case (true, false): kitL("Add up \(total) with \(decimals) decimals: \(sample).")
        }
        return TemplateSentence(text, emphasis: [total, sample])
    }

    private var identitySentence: TemplateSentence {
        guard !identity.isEmpty else { return TemplateSentence(kitL("Every message counts, even a repeat.")) }
        let list = identity.formatted(.list(type: .and))
        return TemplateSentence(kitL("The same \(list) twice counts once."), emphasis: identity)
    }

    private var splitSentence: TemplateSentence {
        guard let splitBy else { return TemplateSentence(kitL("No split.")) }
        return TemplateSentence(kitL("Split the totals by \(splitBy)."), emphasis: [splitBy])
    }

    private var columnsSentence: TemplateSentence {
        guard !columns.isEmpty else { return TemplateSentence(kitL("Each row shows only the time.")) }
        let list = columns.joined(separator: " · ")
        return TemplateSentence(kitL("Each row shows \(list)."), emphasis: [list])
    }
}

extension TemplateSpec {
    /// The sentences for a stored template; `examples` supply the number sample.
    public func sentences(examples: [TemplateExample] = []) -> [TemplateSentence] {
        TemplateDraft(spec: self, examples: examples).sentences
    }
}
