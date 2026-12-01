// The bot-channel screen for an integration (webhook bot) session: fixed header with Notify, then
// one scroll surface with the record chart cards (one per template that has had records), the filter
// (when the events span two or more kinds) and day-grouped rows; a quiet footer replaces the composer.
// Exports BotChannelView. Dependencies: SwiftUI, HibossKit, BotChannelModel and the BotChannel parts.

import HibossKit
import SwiftUI

struct BotChannelView: View {
    let title: String
    /// The session's loaded messages from the history snapshot; live messages arrive through it.
    let messages: [HistoryMessage]
    let isLoading: Bool
    let now: Date
    @ObservedObject var model: BotChannelModel
    var palette: BotChannelPalette = .mac

    var body: some View {
        VStack(spacing: 0) {
            BotChannelHeader(title: title, agentName: messages.first?.agentName, model: model)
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
        .accessibilityIdentifier("bot-channel")
    }

    /// The newest message id: the chart reloads whenever the bot posts.
    private var revision: String {
        model.timeline.events.first?.id.rawValue ?? ""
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
