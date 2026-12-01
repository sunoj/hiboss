// The tracked-event form with the preview pinned above it: Name, Total this number (Unit,
// Decimals), One event is identified by, Split by, Show in each row and Name the parts of the
// title. Every menu offers only labels the messages contain. Confirm saves and activates in one
// step (a new one is created, then activated); a 409 swaps in the newer version with a notice.
// Exports TemplateEditView. Dependencies: SwiftUI, HibossKit TemplateDraft, ChannelTemplatesStore.

import HibossKit
import SwiftUI

struct TemplateEditView: View {
    enum Mode {
        case template(ChannelTemplate)
        case shape(TemplateShape)
    }

    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    @Binding var path: [TrackedEventsRoute]
    @State private var base: ChannelTemplate?
    @State private var draft: TemplateDraft
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?
    @State private var showsTitleParts = false

    init(templates: ChannelTemplatesStore, mode: Mode, context: TrackedEventsContext,
         path: Binding<[TrackedEventsRoute]>) {
        self.templates = templates
        self.context = context
        _path = path
        switch mode {
        case let .template(template):
            _base = State(initialValue: template)
            _draft = State(initialValue: TemplateDraft(spec: template.spec, examples: context.examples))
        case let .shape(shape):
            _base = State(initialValue: nil)
            let matching = context.examples.filter { $0.title.hasPrefix(shape.titlePrefix) }
            _draft = State(initialValue: TemplateDraft(shape: shape, examples: matching.isEmpty ? [shape.example] : matching))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TemplatePreviewView(draft.preview(), palette: context.palette)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xs)
                .background(Theme.paper)
            Form {
                if let notice { Section { TrackedEventsNotice(text: notice) } }
                TemplateEditSections(draft: $draft)
                Section {
                    // A button, not a NavigationLink: links are inactive while the form is in edit mode
                    // (which the column list needs for its drag handles).
                    Button { showsTitleParts = true } label: {
                        LabeledContent {
                            HStack(spacing: Space.xxs) {
                                Text("Optional")
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.ink3).accessibilityHidden(true)
                            }
                        } label: {
                            Text("Name the parts of the title").foregroundStyle(Theme.ink)
                        }
                    }
                    .accessibilityIdentifier("template-title-parts")
                } footer: {
                    Text("Only needed when a value appears in the title and nowhere else.")
                }
                footer
            }
            .environment(\.editMode, .constant(.active))
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(Text(base == nil ? String(localized: "Write by hand") : String(localized: "Edit: \(draft.displayName)")))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar { toolbar }
        .navigationDestination(isPresented: $showsTitleParts) { TemplateTitlePartsView(draft: $draft) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("template-edit-form")
    }

    @ViewBuilder private var footer: some View {
        let issue = draft.issues.first
        if issue != nil || error != nil {
            Section {
                if let issue { Text(verbatim: issue.message).font(.footnote).foregroundStyle(Theme.ink2) }
                if let error {
                    Text(verbatim: error).font(.footnote).foregroundStyle(Theme.negative)
                        .accessibilityIdentifier("template-error")
                }
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { if !path.isEmpty { path.removeLast() } }
        }
        ToolbarItem(placement: .confirmationAction) {
            ZStack {
                Button("Confirm") { Task { await confirm() } }
                    .fontWeight(.semibold)
                    .opacity(saving ? 0 : 1)
                    .disabled(!draft.isValid || saving)
                    .accessibilityIdentifier("template-form-confirm")
                if saving { ProgressView() }
            }
        }
    }

    private func confirm() async {
        saving = true
        error = nil
        defer { saving = false }
        var outcome: ChannelTemplatesStore.SaveOutcome
        if let base {
            outcome = await templates.activate(base, spec: draft.spec)
        } else {
            outcome = await templates.createSuggestion(draft.spec)
            if case let .saved(created) = outcome {
                // A failed confirm keeps the new suggestion; the next Confirm activates it.
                base = created
                outcome = await templates.activate(created)
            }
        }
        switch outcome {
        case .saved:
            path.removeAll()
        case let .changed(newer):
            notice = ChannelTemplateError.changed.errorDescription
            if let newer {
                base = newer
                draft = TemplateDraft(spec: newer.spec, examples: context.examples)
            }
        case let .failed(message):
            error = message
        }
    }
}
