// One tracked event that is on or off: status, since when, volume and shape, then what it does in
// sentences. Active: Edit and Turn off; off: Turn on and Delete (delete only when off). Turn off
// and Delete ask once, in place of the footer, so nothing above moves: Turn off says what leaves
// the channel, what stays, and that turning it on rebuilds the last 24 hours. Viewers read only.
// Exports TemplateDetailView. Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TemplateDetailView: View {
    enum Confirmation { case turnOff, delete }

    @ObservedObject var templates: ChannelTemplatesStore
    let templateID: String
    let context: TrackedEventsContext
    @ObservedObject var navigator: TrackedEventsNavigator
    @State private var confirming: Confirmation?
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    init(templates: ChannelTemplatesStore, templateID: String, context: TrackedEventsContext,
         navigator: TrackedEventsNavigator, confirming: Confirmation? = nil) {
        self.templates = templates
        self.templateID = templateID
        self.context = context
        self.navigator = navigator
        _confirming = State(initialValue: confirming)
    }

    private var template: ChannelTemplate? { templates.template(id: templateID) }

    var body: some View {
        TrackedEventsScreen(title: template?.name ?? L("Tracked events"), channel: context.channel,
                            status: template?.status, onBack: navigator.canGoBack ? { navigator.back() } : nil) {
            ScrollView {
                if let template {
                    content(template).padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
                } else {
                    Text(verbatim: ChannelTemplateError.notFound.errorDescription ?? "")
                        .foregroundStyle(TodayStyle.secondary).padding(20)
                }
            }
        } footer: {
            if let template { footer(template) } else { closeButton }
        }
        .disabled(saving)
        .accessibilityIdentifier("template-detail")
    }

    private func content(_ template: ChannelTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let notice { TrackedEventsNotice(text: notice) }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                fact(L("Status")) { TrackedEventStatusPill(status: template.status) }
                if let since = template.updated {
                    fact(L("Since")) { Text(since, format: .dateTime.day().month(.abbreviated).hour().minute()) }
                }
                fact(L("Volume")) { Text(verbatim: template.summary(events: context.events[template.id])) }
                fact(L("Messages")) {
                    Text(verbatim: template.shapeLine).font(.callout.monospaced()).foregroundStyle(TodayStyle.secondary)
                }
            }
            .font(.callout)
            .trackedEventsCard()
            TemplateSentencesCard(sentences: template.spec.sentences(examples: context.examples))
        }
    }

    private func fact(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        GridRow {
            Text(verbatim: label).foregroundStyle(TodayStyle.secondary).gridColumnAlignment(.trailing)
            value()
        }
    }

    @ViewBuilder private func footer(_ template: ChannelTemplate) -> some View {
        if let confirming, templates.canConfirm {
            TemplateConfirmBar(confirmation: confirming, name: template.name,
                               onCancel: { self.confirming = nil },
                               onConfirm: { Task { await run(confirming, template) } })
        } else if templates.canConfirm {
            actions(template)
        } else {
            Text(verbatim: ChannelTemplateError.forbidden.errorDescription ?? "").font(.caption)
                .foregroundStyle(TodayStyle.secondary)
            Spacer(minLength: 0)
            closeButton
        }
    }

    @ViewBuilder private func actions(_ template: ChannelTemplate) -> some View {
        if template.status == .active {
            Button(L("Turn off…"), role: .destructive) { error = nil; confirming = .turnOff }
                .accessibilityIdentifier("template-turn-off")
        } else {
            Button(L("Delete…"), role: .destructive) { error = nil; confirming = .delete }
                .accessibilityIdentifier("template-delete")
        }
        message(template)
        Spacer(minLength: 0)
        if template.status == .active {
            Button(L("Edit")) { navigator.push(.edit(template.id)) }
                .accessibilityIdentifier("template-detail-edit")
            closeButton
        } else {
            closeButton
            Button { Task { await run(nil, template) } } label: {
                HStack(spacing: 6) {
                    if saving { ProgressView().controlSize(.small) }
                    Text(L("Turn on"))
                }
            }
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("template-turn-on")
        }
    }

    @ViewBuilder private func message(_ template: ChannelTemplate) -> some View {
        if let error {
            Text(verbatim: error).font(.caption).foregroundStyle(TodayStyle.signal).lineLimit(2)
                .accessibilityIdentifier("template-error")
        } else if template.status == .disabled {
            Text(L("Turning it on rebuilds the last 24 hours from the channel’s messages.")).font(.caption)
                .foregroundStyle(TodayStyle.secondary).lineLimit(2)
        }
    }

    private var closeButton: some View {
        Button(L("Done")) { navigator.close() }.accessibilityIdentifier("template-detail-done")
    }

    /// Turn off or delete (after the confirmation), or turn on (`nil`).
    private func run(_ action: Confirmation?, _ template: ChannelTemplate) async {
        saving = true
        error = nil
        defer { saving = false; confirming = nil }
        if action == .delete {
            if let failure = await templates.delete(template) { error = failure } else { navigator.back() }
            return
        }
        let outcome = action == .turnOff ? await templates.turnOff(template) : await templates.activate(template)
        switch outcome {
        case .saved: notice = nil
        case .changed: notice = ChannelTemplateError.changed.errorDescription
        case let .failed(message): error = message
        }
    }
}

/// The one confirmation, in place of the footer's buttons.
private struct TemplateConfirmBar: View {
    let confirmation: TemplateDetailView.Confirmation
    let name: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(TodayStyle.signal)
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.callout.weight(.semibold)).foregroundStyle(TodayStyle.ink)
            Text(verbatim: detail).font(.caption).foregroundStyle(TodayStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("template-confirmation")
        Spacer(minLength: 8)
        Button(L("Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
        Button(confirmation == .turnOff ? L("Turn off") : L("Delete"), role: .destructive, action: onConfirm)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("template-confirm-\(confirmation == .turnOff ? "off" : "delete")")
    }

    private var title: String {
        confirmation == .turnOff ? L("Turn off “\(name)”?") : L("Delete “\(name)”?")
    }

    private var detail: String {
        confirmation == .turnOff
            ? L("The chart and the “× \(name)” rows leave this channel. The messages stay. Turning it on again rebuilds the last 24 hours.")
            : L("Its chart history is deleted too. The messages stay.")
    }
}
