// The bot channel's info sheet, opened by (i): Mark all handled, Notify (the same setting as the bottom bar), then
// Tracked events (active, suggested, off) with "Suggest from recent messages" and "Write one by
// hand" for admins and managers; viewers see the list read-only. Every tracked-event screen is
// pushed on this sheet's stack. Exports ChannelInfoSheet.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, BotChannelModel, the TrackedEvents views.

import HibossKit
import SwiftUI

struct ChannelInfoSheet: View {
    let title: String
    let sessionID: String
    @ObservedObject var channel: BotChannelModel
    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    let onNotify: @MainActor @Sendable (ChannelNotifyLevel) -> Void
    @State private var path: [TrackedEventsRoute]
    @State private var suggestError: String?
    @Environment(\.dismiss) private var dismiss

    init(title: String, sessionID: String, channel: BotChannelModel, templates: ChannelTemplatesStore,
         context: TrackedEventsContext, path: [TrackedEventsRoute] = [],
         onNotify: @escaping @MainActor @Sendable (ChannelNotifyLevel) -> Void) {
        self.title = title
        self.sessionID = sessionID
        self.channel = channel
        self.templates = templates
        self.context = context
        self.onNotify = onNotify
        _path = State(initialValue: path)
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                BotChannelAlertsSection(sessionID: sessionID, events: channel.timeline.events)
                notifySection
                trackedSection
                if templates.canConfirm { actionsSection }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("channel-info-close")
                }
            }
            .navigationDestination(for: TrackedEventsRoute.self, destination: destination)
            .refreshable { await templates.load() }
        }
        .task { await templates.load() }
        .accessibilityIdentifier("channel-info-sheet")
    }

    private var notifySection: some View {
        Section {
            Picker(selection: Binding(get: { channel.notify ?? .default }, set: onNotify)) {
                ForEach(ChannelNotifyLevel.allCases, id: \.self) { level in
                    Text(verbatim: level.title).tag(level)
                }
            } label: {
                Text("Notify")
            }
            .pickerStyle(.menu)
            .disabled(channel.savingNotify)
            .accessibilityIdentifier("channel-info-notify")
            if let error = channel.notifyError {
                Text(verbatim: error).font(.footnote).foregroundStyle(Theme.negative)
            }
        } header: {
            Text("Notifications")
        }
    }

    @ViewBuilder private var trackedSection: some View {
        Section {
            switch templates.phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: ControlMetric.fullWidth)
            case let .failed(message):
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: message).font(.footnote).foregroundStyle(Theme.ink2)
                    Button("Retry") { Task { await templates.load() } }
                }
            case .loaded where templates.templates.isEmpty:
                Text("No tracked events yet.").foregroundStyle(Theme.ink2)
            case .loaded:
                ForEach(templates.templates) { template in
                    NavigationLink(value: TrackedEventsRoute.template(template.id)) {
                        TrackedEventRow(template: template, events: context.events[template.id])
                    }
                }
            }
        } header: {
            Text("Tracked events")
        } footer: {
            if !templates.canConfirm {
                Text("Tracked events turn messages that repeat into a chart and grouped rows in this channel.")
            }
        }
    }

    private var actionsSection: some View {
        Section {
            suggestRow
            NavigationLink(value: TrackedEventsRoute.shapes) {
                Label("Write one by hand", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("tracked-events-write")
        } footer: {
            Text("Tracked events turn messages that repeat into a chart and grouped rows in this channel. A suggestion does nothing until you confirm it. Up to \(ChannelTemplateLimits.activePerChannel) can be on at once.")
        }
    }

    private var suggestRow: some View {
        Button { Task { await suggest() } } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "sparkles").foregroundStyle(greyed ? Theme.ink3 : Theme.live)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggest from recent messages").foregroundStyle(greyed ? Theme.ink3 : Theme.ink)
                    Text(verbatim: suggestDetail).font(.footnote)
                        .foregroundStyle(suggestError == nil ? Theme.ink2 : Theme.negative)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.xs)
                if templates.suggest == .working { ProgressView() }
            }
        }
        .disabled(templates.suggest != .ready)
        .accessibilityIdentifier("tracked-events-suggest")
    }

    private var greyed: Bool { templates.suggest == .unavailable || templates.suggest == .dailyLimit }

    private var suggestDetail: String {
        if let suggestError { return suggestError }
        switch templates.suggest {
        case .unavailable: return ChannelTemplateError.unavailable.errorDescription ?? ""
        case .dailyLimit: return ChannelTemplateError.dailyLimit.errorDescription ?? ""
        case .ready, .working: return String(localized: "Looks at the last 200 messages for a shape that repeats.")
        }
    }

    private func suggest() async {
        suggestError = nil
        switch await templates.propose() {
        case let .proposed(template): path.append(.template(template.id))
        case .nothingRepeats: path.append(.nothingRepeats)
        case let .failed(message): if !greyed { suggestError = message }
        }
    }

    @ViewBuilder private func destination(_ route: TrackedEventsRoute) -> some View {
        switch route {
        case let .template(id):
            if templates.template(id: id)?.status == .proposed {
                TemplateProposalView(templates: templates, templateID: id, context: context, path: $path)
            } else {
                TemplateDetailView(templates: templates, templateID: id, context: context, path: $path)
            }
        case let .edit(id):
            if let template = templates.template(id: id) {
                TemplateEditView(templates: templates, mode: .template(template), context: context, path: $path)
            }
        case .shapes:
            StartFromMessageView(templates: templates, path: $path)
        case let .create(shape):
            TemplateEditView(templates: templates, mode: .shape(shape), context: context, path: $path)
        case .nothingRepeats:
            NothingRepeatsView(templates: templates, path: $path)
        }
    }
}
