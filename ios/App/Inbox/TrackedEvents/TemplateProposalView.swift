// A suggestion, read as sentences first: What we found (the title prefix in bold with the rest of
// the latest title greyed, the field chips, how often it was seen, the latest example), What it
// will do (the plain sentences) and the dashed preview. Confirm activates it, Edit opens the
// controls, Not now keeps the suggestion and only hides the channel's hint. Viewers read only.
// Exports TemplateProposalView and TemplateSentencesCard.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, TemplateDraft, TemplatePreviewView.

import HibossKit
import SwiftUI

struct TemplateProposalView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let templateID: String
    let context: TrackedEventsContext
    @Binding var path: [TrackedEventsRoute]
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    var body: some View {
        ScrollView {
            if let template = templates.template(id: templateID) {
                content(template, draft: TemplateDraft(spec: template.spec, examples: context.examples))
            } else {
                Text("This tracked event no longer exists.").foregroundStyle(Theme.ink2).padding(Space.m)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(Text("Suggested: \(templates.template(id: templateID)?.name ?? "")"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("template-proposal")
    }

    private func content(_ template: ChannelTemplate, draft: TemplateDraft) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let notice { TrackedEventsNotice(text: notice) }
            TemplateFoundCard(template: template, draft: draft)
            TemplateSentencesCard(sentences: draft.sentences)
            TemplatePreviewView(draft.preview(), palette: context.palette,
                                footnote: String(localized: "After you confirm, the chart fills from the last 24 hours."))
            if templates.canConfirm { buttons(template) }
        }
        .padding(Space.m)
        .frame(maxWidth: ReadableWidth.maximum)
        .frame(maxWidth: .infinity)
    }

    private func buttons(_ template: ChannelTemplate) -> some View {
        VStack(spacing: Space.xs) {
            Button { Task { await confirm(template) } } label: {
                HStack {
                    Text("Confirm")
                    if saving { ProgressView().tint(Theme.onAccent) }
                }
            }
            .hbButton(.primary, alignment: .center)
            .accessibilityIdentifier("template-confirm")
            Button("Edit") { path.append(.edit(template.id)) }
                .hbButton(.secondary, alignment: .center)
                .accessibilityIdentifier("template-edit")
            Button("Not now") {
                templates.dismissHint(template)
                if !path.isEmpty { path.removeLast() }
            }
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
            .accessibilityIdentifier("template-not-now")
            if let error {
                Text(verbatim: error).font(.footnote).foregroundStyle(Theme.negative)
                    .accessibilityIdentifier("template-error")
            }
        }
        .disabled(saving)
    }

    private func confirm(_ template: ChannelTemplate) async {
        saving = true
        error = nil
        defer { saving = false }
        switch await templates.activate(template) {
        case .saved: path.removeAll()
        case .changed: notice = ChannelTemplateError.changed.errorDescription
        case let .failed(message): error = message
        }
    }
}

/// What we found: the matched title prefix in bold, the field chips, how often, the latest example.
struct TemplateFoundCard: View {
    let template: ChannelTemplate
    let draft: TemplateDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("What we found").hbSectionHeader()
            titleLine
            BotFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(draft.fields, id: \.self) { field in TrackedEventChip(text: field) }
            }
            Text("Seen \(template.seen) times in the last 200 messages").font(.footnote).foregroundStyle(Theme.ink2)
            if let example = draft.previewExamples(limit: 1).first { exampleList(example) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hbCard()
    }

    private var titleLine: some View {
        let latest = draft.previewExamples(limit: 1).first?.title ?? draft.titlePrefix
        let rest = latest.hasPrefix(draft.titlePrefix) ? String(latest.dropFirst(draft.titlePrefix.count)) : ""
        var prefix = AttributedString(draft.titlePrefix)
        prefix.inlinePresentationIntent = .stronglyEmphasized
        prefix.foregroundColor = Theme.ink
        var tail = AttributedString(rest)
        tail.foregroundColor = Theme.ink3
        return Text(prefix + tail).font(.body).lineLimit(2)
    }

    private func exampleList(_ example: TemplateExample) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Latest example").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink2)
            Grid(alignment: .leading, horizontalSpacing: Space.s, verticalSpacing: 3) {
                GridRow {
                    Text("title").font(.hbMono).foregroundStyle(Theme.ink3)
                    Text(verbatim: example.title).font(.footnote).lineLimit(1)
                }
                ForEach(Array(example.fields.enumerated()), id: \.offset) { _, field in
                    GridRow {
                        Text(verbatim: field.name).font(.hbMono).foregroundStyle(Theme.ink3)
                        Text(verbatim: field.value).font(.footnote).lineLimit(1)
                    }
                }
            }
        }
        .padding(.top, Space.xxs)
    }
}

/// What it will do: the plain sentences, read in order.
struct TemplateSentencesCard: View {
    let sentences: [TemplateSentence]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("What it will do").hbSectionHeader()
            ForEach(sentences) { sentence in
                Text(sentence.attributed).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hbCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("template-sentences")
    }
}

/// A field label as a mono chip; selected chips are filled.
struct TrackedEventChip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(verbatim: text).font(.hbMono)
            .foregroundStyle(selected ? Theme.live : Theme.ink2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(selected ? Theme.liveSoft : Theme.surface2,
                        in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
    }
}

/// A one-line notice above a form: the version shown changed under the boss.
struct TrackedEventsNotice: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
            .font(.footnote)
            .foregroundStyle(Theme.ink)
            .padding(Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.signalSoft, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .accessibilityIdentifier("template-changed-notice")
    }
}
