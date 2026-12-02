// Shared title-part choices for the iOS and macOS tracked-event editors.
// Uses the draft's matching examples, selected separators and names assigned to other parts.

extension TemplateDraft {
    public var previewTitles: [String] { previewExamples().map(\.title) }

    public var separatorChoices: [String] {
        let titles = previewTitles
        let found = TemplateTitle.candidates(in: titles.isEmpty ? examples.prefix(3).map(\.title) : titles)
        return found + separators.filter { !found.contains($0) }
    }

    public func partName(at index: Int) -> String? {
        guard partNames.indices.contains(index), partNames[index] != TemplateSpec.Title.ignored else { return nil }
        return partNames[index]
    }

    public func availablePartNames(at index: Int) -> [String] {
        let current = partName(at: index) ?? TemplateSpec.Title.ignored
        let taken = Set(partNames).subtracting([current])
        return nameOptions(forPart: index).filter { !taken.contains($0) }
    }
}
