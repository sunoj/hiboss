// Manage, the sheet's root: every tracked event (active, suggested, off) with its shape and what
// it does; admins and managers also get "Write by hand…" and "Suggest from recent messages" (greyed
// with its reason when the server has no key or the daily limit is used). Viewers read only.
// States: loading, failed (Retry), none yet. Exports TrackedEventsManageView.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, TrackedEventsNavigator, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TrackedEventsManageView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    @ObservedObject var navigator: TrackedEventsNavigator
    @State private var suggestError: String?

    var body: some View {
        TrackedEventsScreen(title: L("Tracked events"), channel: context.channel) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    list
                    Text(verbatim: footnote).font(.caption).foregroundStyle(TodayStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if templates.canConfirm { suggestReason }
                }
                .padding(20)
            }
        } footer: {
            if templates.canConfirm {
                Button(L("Write by hand…")) { navigator.push(.shapes) }
                    .accessibilityIdentifier("tracked-events-write")
                suggestButton
            }
            Spacer(minLength: 0)
            Button(L("Done")) { navigator.close() }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("tracked-events-done")
        }
        .task {
            await templates.load()
            if navigator.suggestsOnOpen {
                navigator.suggestsOnOpen = false
                await suggest()
            }
        }
        .accessibilityIdentifier("tracked-events-manage")
    }

    @ViewBuilder private var list: some View {
        switch templates.phase {
        case .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
        case let .failed(message):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: message).font(.callout).foregroundStyle(TodayStyle.secondary)
                Button(L("Retry")) { Task { await templates.load() } }
            }
            .trackedEventsCard()
        case .loaded where templates.templates.isEmpty:
            Text(L("No tracked events yet.")).foregroundStyle(TodayStyle.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
                .trackedEventsCard()
        case .loaded:
            VStack(spacing: 0) {
                ForEach(Array(templates.templates.enumerated()), id: \.element.id) { index, template in
                    if index > 0 { Divider().padding(.leading, 116) }
                    row(template)
                }
            }
            .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TodayStyle.hairline, lineWidth: 0.5)
            }
        }
    }

    private func row(_ template: ChannelTemplate) -> some View {
        Button { navigator.push(.template(template.id)) } label: {
            HStack {
                TrackedEventRow(template: template, events: context.events[template.id])
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(TodayStyle.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footnote: String {
        templates.canConfirm
            ? L("Tracked events turn messages that repeat into a chart and grouped rows in this channel. A suggestion does nothing until you confirm it. Up to \(ChannelTemplateLimits.activePerChannel) can be on at once.")
            : L("Tracked events turn messages that repeat into a chart and grouped rows in this channel.") + " "
                + (ChannelTemplateError.forbidden.errorDescription ?? "")
    }

    private var suggestButton: some View {
        Button { Task { await suggest() } } label: {
            HStack(spacing: 6) {
                if templates.suggest == .working {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "sparkles").accessibilityHidden(true)
                }
                Text(L("Suggest from recent messages"))
            }
        }
        .disabled(templates.suggest != .ready)
        .accessibilityIdentifier("tracked-events-suggest")
    }

    /// One line under the list: why Suggest is greyed, or why it just failed.
    @ViewBuilder private var suggestReason: some View {
        if let text = suggestError ?? greyedReason {
            Label { Text(verbatim: text) } icon: { Image(systemName: "info.circle") }
                .font(.caption)
                .foregroundStyle(suggestError == nil ? TodayStyle.secondary : TodayStyle.signal)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tracked-events-suggest-reason")
        }
    }

    private var greyedReason: String? {
        switch templates.suggest {
        case .unavailable: ChannelTemplateError.unavailable.errorDescription
        case .dailyLimit: ChannelTemplateError.dailyLimit.errorDescription
        case .ready, .working: nil
        }
    }

    private func suggest() async {
        suggestError = nil
        switch await templates.propose() {
        case let .proposed(template): navigator.push(.template(template.id))
        case .nothingRepeats: navigator.push(.nothingRepeats)
        case let .failed(message): if greyedReason == nil { suggestError = message }
        }
    }
}
