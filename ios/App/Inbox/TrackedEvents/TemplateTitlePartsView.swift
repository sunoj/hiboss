// "Name the parts of the title": choose up to 3 separators found in the channel's own titles,
// then give each part of the latest title a name or leave it ignored. A table shows how the last
// three titles split, so a wrong separator shows at once; a note says a field wins over a part
// with the same name. Exports TemplateTitlePartsView. Dependencies: SwiftUI, HibossKit TemplateDraft.

import HibossKit
import SwiftUI

struct TemplateTitlePartsView: View {
    @Binding var draft: TemplateDraft
    @Environment(\.dismiss) private var dismiss

    private var titles: [String] { Array(draft.previewExamples(limit: 3).map(\.title)) }
    private var candidates: [String] {
        let found = TemplateTitle.candidates(in: titles.isEmpty ? draft.examples.prefix(3).map(\.title) : titles)
        return found + draft.separators.filter { !found.contains($0) }
    }

    var body: some View {
        Form {
            separatorsSection
            if draft.partCount > 0 {
                partsSection
                if !titles.isEmpty { splitsSection }
            }
        }
        .navigationTitle(Text("Title parts"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("template-title-parts-screen")
    }

    private var separatorsSection: some View {
        Section {
            if candidates.isEmpty {
                Text("These titles have no separator to split at.").foregroundStyle(Theme.ink2)
            } else {
                BotFlowLayout(spacing: Space.xs, lineSpacing: Space.xs) {
                    ForEach(candidates, id: \.self) { separator in
                        let selected = draft.separators.contains(separator)
                        Button { draft.toggleSeparator(separator) } label: {
                            TrackedEventChip(text: TemplateTitle.display(separator), selected: selected)
                                .frame(minWidth: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected, .isToggle] : .isToggle)
                        .accessibilityIdentifier("title-separator-\(TemplateTitle.display(separator))")
                    }
                }
                .padding(.vertical, Space.xxs)
            }
        } header: {
            Text("Split the title at")
        } footer: {
            Text("Up to \(ChannelTemplateLimits.separators) separators. Example title: \(draft.latestMatch?.title ?? "")")
        }
    }

    private var partsSection: some View {
        Section {
            let parts = TemplateTitle.parts(of: draft.latestMatch?.title ?? "", separators: draft.separators)
            ForEach(0..<draft.partCount, id: \.self) { index in
                Picker(selection: name(index)) {
                    Text("ignore").tag(String?.none)
                    ForEach(options(index), id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(verbatim: (index + 1).formatted()).font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.ink3).monospacedDigit()
                        Text(verbatim: parts.indices.contains(index) ? parts[index] : "").lineLimit(1)
                    }
                }
                .accessibilityIdentifier("title-part-\(index + 1)")
            }
        } footer: {
            if !draft.partsShadowedByFields.isEmpty {
                let list = draft.partsShadowedByFields.formatted(.list(type: .and))
                Text("\(list) are also fields of this message. The field wins when both exist; name a part only when the value is missing from the fields.")
            }
        }
    }

    private var splitsSection: some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: Space.s, verticalSpacing: Space.xxs) {
                ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                    GridRow {
                        ForEach(Array(TemplateTitle.parts(of: title, separators: draft.separators).enumerated()),
                                id: \.offset) { _, part in
                            Text(verbatim: part).font(.footnote).lineLimit(1)
                        }
                    }
                }
            }
        } header: {
            Text("Parts from the latest \(titles.count) titles")
        }
    }

    /// A part's name choices: the shape's fields and a name of its own; a name another part
    /// already uses stays on that part.
    private func options(_ index: Int) -> [String] {
        let current = draft.partNames.indices.contains(index) ? draft.partNames[index] : TemplateSpec.Title.ignored
        let taken = Set(draft.partNames).subtracting([current])
        return draft.nameOptions(forPart: index).filter { !taken.contains($0) }
    }

    private func name(_ index: Int) -> Binding<String?> {
        Binding(get: {
            let name = draft.partNames.indices.contains(index) ? draft.partNames[index] : TemplateSpec.Title.ignored
            return name == TemplateSpec.Title.ignored ? nil : name
        }, set: { draft.setPartName(index, to: $0) })
    }
}
