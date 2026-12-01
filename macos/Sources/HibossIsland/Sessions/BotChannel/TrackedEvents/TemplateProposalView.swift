// A tracked event as one sheet. A suggestion opens on sentences: What we found, What it will do
// and the dashed preview, with Not now · Edit · Confirm. Edit (and an active template's edit, or a
// new one written by hand) keeps those on the left, updating live with the preview pinned at the
// bottom, and puts the controls on the right; Confirm saves and activates in one step. A 409 swaps in the newer version with a notice;
// other errors show in the footer and the form keeps its values. Viewers read only.
// Exports TemplateProposalView. Dependencies: SwiftUI, HibossKit TemplateDraft, ChannelTemplatesStore.

import HibossKit
import SwiftUI

struct TemplateProposalView: View {
    enum Mode {
        case proposal(ChannelTemplate)
        case edit(ChannelTemplate)
        case create(TemplateShape)
    }

    @ObservedObject var templates: ChannelTemplatesStore
    let mode: Mode
    let context: TrackedEventsContext
    @ObservedObject var navigator: TrackedEventsNavigator
    @State private var base: ChannelTemplate?
    @State private var draft: TemplateDraft
    @State private var editing: Bool
    @State private var showsTitleParts: Bool
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    init(templates: ChannelTemplatesStore, mode: Mode, context: TrackedEventsContext,
         navigator: TrackedEventsNavigator, editing: Bool? = nil, showsTitleParts: Bool = false) {
        self.templates = templates
        self.mode = mode
        self.context = context
        self.navigator = navigator
        switch mode {
        case let .proposal(template), let .edit(template):
            _base = State(initialValue: template)
            _draft = State(initialValue: TemplateDraft(spec: template.spec, examples: context.examples))
        case let .create(shape):
            _base = State(initialValue: nil)
            let matching = context.examples.filter { $0.title.hasPrefix(shape.titlePrefix) }
            _draft = State(initialValue: TemplateDraft(shape: shape, examples: matching))
        }
        let opensOnControls: Bool = if case .proposal = mode { false } else { true }
        _editing = State(initialValue: editing ?? opensOnControls)
        _showsTitleParts = State(initialValue: showsTitleParts)
    }

    private var isProposal: Bool { if case .proposal = mode { true } else { false } }
    private var canEdit: Bool { templates.canConfirm }

    var body: some View {
        TrackedEventsScreen(title: title, channel: context.channel, status: base?.status,
                            onBack: navigator.canGoBack ? { navigator.back() } : nil) {
            if editing && canEdit { editLayout } else { readLayout }
        } footer: {
            footer
        }
        .disabled(saving)
        .accessibilityIdentifier(editing ? "template-edit-form" : "template-proposal")
    }

    private var title: String {
        switch mode {
        case .proposal where !editing: L("Suggested: \(base?.name ?? draft.displayName)")
        case .create: L("Write by hand")
        case .proposal, .edit: L("Edit: \(draft.displayName)")
        }
    }

    /// Sentences first: one readable column.
    private var readLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                summary(footnote: L("After you confirm, the chart fills from the last 24 hours."))
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }

    /// What was found and the live preview on the left, the controls on the right.
    private var editLayout: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) { found }.padding(16)
                }
                // Pinned under the scroll, so every change shows in the preview at once.
                TemplatePreviewView(draft.preview(), palette: context.palette)
                    .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 4)
            }
            .frame(width: 350)
            .background(TodayStyle.ground)
            Divider()
            Group {
                if showsTitleParts {
                    TemplateTitlePartsPanel(draft: $draft) { showsTitleParts = false }
                } else {
                    TemplateEditControls(draft: $draft) { showsTitleParts = true }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func summary(footnote: String?) -> some View {
        found
        TemplatePreviewView(draft.preview(), palette: context.palette, footnote: footnote)
    }

    /// The notice, What we found and What it will do.
    @ViewBuilder private var found: some View {
        if let notice { TrackedEventsNotice(text: notice) }
        TemplateFoundCard(seen: base?.seen ?? shapeCount, draft: draft)
        TemplateSentencesCard(sentences: draft.sentences)
    }

    private var shapeCount: Int? {
        if case let .create(shape) = mode { return shape.count }
        return nil
    }

    @ViewBuilder private var footer: some View {
        if !canEdit {
            Text(verbatim: ChannelTemplateError.forbidden.errorDescription ?? "").font(.caption)
                .foregroundStyle(TodayStyle.secondary)
            Spacer(minLength: 0)
            Button(L("Done")) { navigator.close() }.keyboardShortcut(.defaultAction)
        } else if editing {
            Button(L("Cancel")) { cancelEdit() }.keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("template-cancel")
            footerMessage
            Spacer(minLength: 0)
            confirmButton.disabled(!draft.isValid)
        } else {
            Button(L("Not now")) { notNow() }.accessibilityIdentifier("template-not-now")
            footerMessage
            Spacer(minLength: 0)
            Button(L("Edit")) { editing = true }.accessibilityIdentifier("template-edit")
            confirmButton
        }
    }

    /// The save error, else (while editing) what keeps Confirm greyed.
    @ViewBuilder private var footerMessage: some View {
        if let error {
            Text(verbatim: error).font(.caption).foregroundStyle(TodayStyle.signal).lineLimit(2)
                .accessibilityIdentifier("template-error")
        } else if editing, let issue = draft.issues.first {
            Text(verbatim: issue.message).font(.caption).foregroundStyle(TodayStyle.secondary).lineLimit(2)
        }
    }

    private var confirmButton: some View {
        Button { Task { await confirm() } } label: {
            HStack(spacing: 6) {
                if saving { ProgressView().controlSize(.small) }
                Text(L("Confirm"))
            }
        }
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("template-confirm")
    }

    private func cancelEdit() {
        guard isProposal, let base else { return navigator.back() }
        draft = TemplateDraft(spec: base.spec, examples: context.examples)
        showsTitleParts = false
        error = nil
        editing = false
    }

    private func notNow() {
        if let base { templates.dismissHint(base) }
        navigator.back()
    }

    private func confirm() async {
        saving = true
        error = nil
        defer { saving = false }
        var outcome: ChannelTemplatesStore.SaveOutcome
        if let base {
            outcome = await templates.activate(base, spec: editing ? draft.spec : nil)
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
            navigator.finish()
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
