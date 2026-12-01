// The controls column of the tracked-event sheet, each offering only the draft's labels: Name,
// Total this number (None, or a field with Unit, Decimals and a format sample), One event is
// identified by (toggle chips), Split by, Show in each row (checked fields in order with up/down,
// then the unchecked ones) and a row that opens Name the parts of the title. Hints say the
// current choice in words. Exports TemplateEditControls.
// Dependencies: SwiftUI, HibossKit TemplateDraft, BotFlowLayout, RecordFormat, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TemplateEditControls: View {
    @Binding var draft: TemplateDraft
    let onTitleParts: () -> Void

    var body: some View {
        Form {
            Section {
                TextField(L("Name"), text: $draft.name)
                    .accessibilityIdentifier("template-name")
            } footer: {
                hint(L("Used for the chart, the filter and “\(RecordFormat.times(3, draft.displayName))”."))
            }
            totalSection
            identitySection
            Section {
                Picker(L("Split by"), selection: Binding(get: { draft.splitBy }, set: { draft.setSplit($0) })) {
                    Text(L("None")).tag(String?.none)
                    ForEach(draft.labels, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                }
                .accessibilityIdentifier("template-split")
            } footer: {
                hint(draft.splitBy.map { L("One line per \($0) in the chart’s table.") } ?? L("No split."))
            }
            TemplateColumnsSection(draft: $draft)
            Section {
                Button(action: onTitleParts) {
                    LabeledContent(L("Name the parts of the title")) {
                        HStack(spacing: 4) {
                            Text(L("Optional"))
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(TodayStyle.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("template-title-parts")
            } footer: {
                hint(L("Only needed when a value appears in the title and nowhere else."))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private var totalSection: some View {
        Section {
            Picker(L("Total this number"), selection: Binding(get: { draft.total }, set: { draft.setTotal($0) })) {
                Text(L("None (just count)")).tag(String?.none)
                ForEach(draft.labels, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            }
            .accessibilityIdentifier("template-total")
            if draft.total != nil {
                TextField(L("Unit"), text: $draft.unit, prompt: Text(L("none")))
                    .accessibilityIdentifier("template-unit")
                Stepper(value: $draft.decimals, in: ChannelTemplateLimits.decimals) {
                    LabeledContent(L("Decimals")) { Text(verbatim: draft.decimals.formatted()).monospacedDigit() }
                }
                .accessibilityIdentifier("template-decimals")
            }
        } footer: {
            hint(formatSample ?? L("Count them; there is no number to add up."))
        }
    }

    /// "'42 s' in a message shows as 42 s · total 131 s".
    private var formatSample: String? {
        guard let total = draft.total, let example = draft.previewExamples(limit: 1).first,
              let raw = draft.value(of: total, in: example) else { return nil }
        return L("“\(raw)” in a message shows as \(draft.formattedSample) · total \(draft.preview().total ?? "")")
    }

    private var identitySection: some View {
        Section {
            BotFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(draft.labels, id: \.self) { label in
                    let selected = draft.identity.contains(label)
                    Button { draft.toggleIdentity(label) } label: {
                        TrackedEventChip(text: label, selected: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: label))
                    .accessibilityAddTraits(selected ? [.isSelected, .isToggle] : .isToggle)
                    .accessibilityIdentifier("template-identity-\(label)")
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text(L("One event is identified by"))
        } footer: {
            hint(identityHint)
        }
    }

    private var identityHint: String {
        guard !draft.identity.isEmpty else {
            return L("Every message counts, even a repeat. Pick fields when a message can arrive twice.")
        }
        let list = draft.identity.formatted(.list(type: .and))
        return L("If a message arrives twice with the same \(list), it counts once. Pick none to count every message.")
    }

    private func hint(_ text: String) -> some View {
        Text(verbatim: text).font(.caption).foregroundStyle(TodayStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Show in each row: the checked fields in column order, each with up/down, then the unchecked.
private struct TemplateColumnsSection: View {
    @Binding var draft: TemplateDraft

    var body: some View {
        Section {
            ForEach(draft.columns, id: \.self) { row($0, shown: true) }
            ForEach(draft.labels.filter { !draft.columns.contains($0) }, id: \.self) { row($0, shown: false) }
        } header: {
            Text(L("Show in each row"))
        } footer: {
            Text(L("Checked fields show in this order. Up to \(ChannelTemplateLimits.labelsPerList)."))
                .font(.caption).foregroundStyle(TodayStyle.secondary)
        }
    }

    private func row(_ label: String, shown: Bool) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { shown }, set: { draft.setColumn(label, shown: $0) })) {
                Text(verbatim: label).font(.body.monospaced())
            }
            .toggleStyle(.checkbox)
            .accessibilityIdentifier("template-column-\(label)")
            Spacer(minLength: 0)
            if shown {
                move(label, by: -1, symbol: "chevron.up", disabled: draft.columns.first == label, name: L("Move up"))
                move(label, by: 1, symbol: "chevron.down", disabled: draft.columns.last == label, name: L("Move down"))
            }
        }
        .accessibilityAction(named: Text(L("Move up"))) { draft.moveColumn(label, by: -1) }
        .accessibilityAction(named: Text(L("Move down"))) { draft.moveColumn(label, by: 1) }
    }

    private func move(_ label: String, by offset: Int, symbol: String, disabled: Bool, name: String) -> some View {
        Button { draft.moveColumn(label, by: offset) } label: {
            Image(systemName: symbol).font(.caption.weight(.semibold)).frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(name)
        .accessibilityLabel(name)
    }
}
