// The role sections of the tracked-event form, each offering only the draft's labels: Name, Total
// this number (None, or a field with Unit, Decimals and a format sample), One event is identified
// by (toggle chips), Split by, and Show in each row (checked fields in order, draggable, with
// move up/down actions for VoiceOver). Hints describe the current choice in words.
// Exports TemplateEditSections. Dependencies: SwiftUI, HibossKit TemplateDraft, BotFlowLayout.

import HibossKit
import SwiftUI

struct TemplateEditSections: View {
    @Binding var draft: TemplateDraft

    var body: some View {
        Section {
            TextField("Name", text: $draft.name)
                .accessibilityIdentifier("template-name")
        } header: {
            Text("Name")
        } footer: {
            Text("Used for the chart, the filter and “\(RecordFormat.times(3, draft.displayName))”.")
        }
        totalSection
        identitySection
        Section {
            Picker(selection: Binding(get: { draft.splitBy }, set: { draft.setSplit($0) })) {
                Text("None").tag(String?.none)
                ForEach(draft.labels, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            } label: {
                Text("Split by")
            }
            .accessibilityIdentifier("template-split")
        } footer: {
            if let split = draft.splitBy { Text("One line per \(split) in the chart’s table.") }
        }
        columnsSection
    }

    private var totalSection: some View {
        Section {
            Picker(selection: Binding(get: { draft.total }, set: { draft.setTotal($0) })) {
                Text("None (just count)").tag(String?.none)
                ForEach(draft.labels, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            } label: {
                Text("Total this number")
            }
            .accessibilityIdentifier("template-total")
            if draft.total != nil {
                LabeledContent {
                    TextField("Unit", text: $draft.unit, prompt: Text("none"))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("template-unit")
                } label: {
                    Text("Unit")
                }
                Stepper(value: $draft.decimals, in: ChannelTemplateLimits.decimals) {
                    LabeledContent { Text(verbatim: draft.decimals.formatted()) } label: { Text("Decimals") }
                }
                .accessibilityIdentifier("template-decimals")
            }
        } footer: {
            if let sample = formatSample { Text(verbatim: sample).monospacedDigit() }
        }
    }

    /// "'42 s' in a message shows as 42 s · total 131 s".
    private var formatSample: String? {
        guard let total = draft.total, let example = draft.previewExamples(limit: 1).first,
              let raw = draft.value(of: total, in: example) else { return nil }
        let preview = draft.preview()
        return String(localized: "“\(raw)” in a message shows as \(draft.formattedSample) · total \(preview.total ?? "")")
    }

    private var identitySection: some View {
        Section {
            BotFlowLayout(spacing: Space.xs, lineSpacing: Space.xs) {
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
            .padding(.vertical, Space.xxs)
        } header: {
            Text("One event is identified by")
        } footer: {
            Text(verbatim: identityHint)
        }
    }

    private var identityHint: String {
        guard !draft.identity.isEmpty else {
            return String(localized: "Every message counts, even a repeat. Pick fields when a message can arrive twice.")
        }
        let list = draft.identity.formatted(.list(type: .and))
        return String(localized: "If a message arrives twice with the same \(list), it counts once. Pick none to count every message.")
    }

    private var columnsSection: some View {
        Section {
            ForEach(draft.columns, id: \.self) { column in
                columnRow(column, shown: true)
            }
            .onMove { draft.moveColumns(fromOffsets: $0, toOffset: $1) }
            ForEach(draft.labels.filter { !draft.columns.contains($0) }, id: \.self) { label in
                columnRow(label, shown: false)
            }
        } header: {
            Text("Show in each row")
        } footer: {
            Text("Drag to reorder. Up to \(ChannelTemplateLimits.labelsPerList).")
        }
    }

    private func columnRow(_ label: String, shown: Bool) -> some View {
        Button { draft.setColumn(label, shown: !shown) } label: {
            HStack(spacing: Space.s) {
                Image(systemName: shown ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(shown ? Theme.live : Theme.ink3)
                    .accessibilityHidden(true)
                Text(verbatim: label).font(.hbMono).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(shown ? [.isSelected, .isToggle] : .isToggle)
        .accessibilityIdentifier("template-column-\(label)")
        .accessibilityAction(named: Text("Move up")) { draft.moveColumn(label, by: -1) }
        .accessibilityAction(named: Text("Move down")) { draft.moveColumn(label, by: 1) }
    }
}
