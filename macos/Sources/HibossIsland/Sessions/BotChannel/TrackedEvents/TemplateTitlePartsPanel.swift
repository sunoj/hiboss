// "Name the parts of the title", in place of the controls column: choose up to 3 separators found
// in the channel's own titles, then give each part of the latest title a name or leave it ignored.
// A table shows how the last three titles split, so a wrong separator shows at once; a note says
// a field wins over a part with the same name. Exports TemplateTitlePartsPanel.
// Dependencies: SwiftUI, HibossKit TemplateDraft, TemplateTitle, BotFlowLayout, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TemplateTitlePartsPanel: View {
    @Binding var draft: TemplateDraft
    let onDone: () -> Void

    private var titles: [String] { draft.previewExamples(limit: 3).map(\.title) }
    private var candidates: [String] {
        let found = TemplateTitle.candidates(in: titles.isEmpty ? draft.examples.prefix(3).map(\.title) : titles)
        return found + draft.separators.filter { !found.contains($0) }
    }

    var body: some View {
        Form {
            Section {
                Button(action: onDone) {
                    Label(L("Done"), systemImage: "chevron.left").font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("title-parts-done")
            } header: {
                Text(L("Name the parts of the title"))
            }
            separatorsSection
            if draft.partCount > 0 {
                partsSection
                if !titles.isEmpty { splitsSection }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("template-title-parts-panel")
    }

    private var separatorsSection: some View {
        Section {
            if candidates.isEmpty {
                Text(L("These titles have no separator to split at.")).foregroundStyle(TodayStyle.secondary)
            } else {
                BotFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(candidates, id: \.self) { separator in
                        let selected = draft.separators.contains(separator)
                        Button { draft.toggleSeparator(separator) } label: {
                            TrackedEventChip(text: TemplateTitle.display(separator), selected: selected)
                                .frame(minWidth: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected, .isToggle] : .isToggle)
                        .accessibilityIdentifier("title-separator-\(TemplateTitle.display(separator))")
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L("Split the title at"))
        } footer: {
            Text(L("Up to \(ChannelTemplateLimits.separators) separators. Example title: \(draft.latestMatch?.title ?? "")"))
                .font(.caption).foregroundStyle(TodayStyle.secondary)
        }
    }

    private var partsSection: some View {
        Section {
            let parts = TemplateTitle.parts(of: draft.latestMatch?.title ?? "", separators: draft.separators)
            ForEach(0..<draft.partCount, id: \.self) { index in
                Picker(selection: name(index)) {
                    Text(L("ignore")).tag(String?.none)
                    ForEach(options(index), id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: (index + 1).formatted()).font(.caption.weight(.semibold))
                            .foregroundStyle(TodayStyle.tertiary).monospacedDigit()
                        Text(verbatim: parts.indices.contains(index) ? parts[index] : "").lineLimit(1)
                    }
                }
                .accessibilityIdentifier("title-part-\(index + 1)")
            }
        } footer: {
            if !draft.partsShadowedByFields.isEmpty {
                let list = draft.partsShadowedByFields.formatted(.list(type: .and))
                Text(L("\(list) are also fields of this message. The field wins when both exist; name a part only when the value is missing from the fields."))
                    .font(.caption).foregroundStyle(TodayStyle.secondary)
            }
        }
    }

    private var splitsSection: some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                    GridRow {
                        ForEach(Array(TemplateTitle.parts(of: title, separators: draft.separators).enumerated()),
                                id: \.offset) { _, part in
                            Text(verbatim: part).font(.callout).lineLimit(1)
                        }
                    }
                }
            }
        } header: {
            Text(L("Parts from the latest \(titles.count) titles"))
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
