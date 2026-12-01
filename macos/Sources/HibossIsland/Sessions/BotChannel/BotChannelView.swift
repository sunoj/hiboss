// The bot-channel screen for an integration (webhook bot) session: fixed header with Tracked events
// and Notify (the Tracked events sheet opens over it, and every change reloads the charts), then
// one scroll surface with the record chart cards (one per template that has had records), the filter
// (when the events span two or more kinds) and day-grouped rows; a quiet footer replaces the composer.
// Exports BotChannelView. Dependencies: SwiftUI, HibossKit, BotChannelModel, ChannelTemplatesStore and the
// BotChannel parts.

import HibossKit
import SwiftUI

struct BotChannelView: View {
    let title: String
    /// The session's loaded messages from the history snapshot; live messages arrive through it.
    let messages: [HistoryMessage]
    let isLoading: Bool
    let now: Date
    @ObservedObject var model: BotChannelModel
    @ObservedObject var templates: ChannelTemplatesStore
    var palette: BotChannelPalette = .mac
    @State private var tracked: TrackedEventsRequest?

    var body: some View {
        VStack(spacing: 0) {
            BotChannelHeader(title: title, agentName: messages.first?.agentName, model: model,
                             templates: templates) { tracked = $0 }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.showsChart {
                        RecordChartView(state: model.chart, style: .wide, palette: palette,
                                        focus: model.filter.templateID, now: now) {
                            Task { await model.loadChart() }
                        }
                    }
                    if model.showsFilter { BotChannelFilterBar(model: model) }
                    content
                }
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            Divider()
            footer
        }
        .background(TodayStyle.ground)
        .onAppear { model.update(messages: messages) }
        .onChange(of: messages) { _, latest in model.update(messages: latest) }
        .task(id: revision) { await model.loadChart() }
        .task { await model.loadNotify() }
        .task { await templates.load() }
        .sheet(item: $tracked) { request in
            TrackedEventsSheet(templates: templates, context: trackedContext, request: request) { tracked = nil }
        }
        .accessibilityIdentifier("bot-channel")
    }

    /// The newest message id and the tracked-event revision: the charts reload whenever the bot
    /// posts and after every tracked-event change.
    private var revision: String {
        "\(model.timeline.events.first?.id.rawValue ?? "")/\(templates.revision)"
    }

    private var trackedContext: TrackedEventsContext {
        TrackedEventsContext(channel: title, examples: model.timeline.templateExamples,
                             events: model.chart.eventsByTemplate, palette: palette)
    }

    @ViewBuilder private var content: some View {
        if model.timeline.events.isEmpty || model.isChartPending {
            if isLoading || model.isChartPending {
                ProgressView(L("Loading messages…")).padding(24).frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(L("No Events Yet"), systemImage: "tray",
                    description: Text(L("Events this bot posts will appear here.")))
                    .padding(.vertical, 24)
            }
        } else {
            BotChannelList(model: model, palette: palette, now: now)
        }
    }

    private var footer: some View {
        Label(L("Bots can't read replies"), systemImage: "arrowshape.turn.up.left")
            .font(.caption).foregroundStyle(TodayStyle.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .accessibilityIdentifier("bot-channel.footer")
    }
}
