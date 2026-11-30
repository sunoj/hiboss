// Screen state for one integration (webhook bot) channel: the event timeline, the fill chart and
// the boss's notify level. Exports BotChannelModel, FillChartServing and the Theme palette.
// Dependencies: HibossKit BotChannelTimeline, FillChart, ChannelNotifyServing; SwiftUI Theme.

import HibossKit
import SwiftUI

/// The fill chart source; the live API and the demo both serve it.
protocol FillChartServing: Sendable {
    func fillChart(sessionID: String) async throws -> FillChart
}

extension HibossAPI: FillChartServing {}

@MainActor
final class BotChannelModel: ObservableObject {
    @Published private(set) var timeline = BotChannelTimeline()
    /// Stays `.loading` only until the first answer; later reloads keep the last card on screen.
    @Published private(set) var chart: FillChartLoadState = .loading
    var chartCache: FillChartCache = .shared
    /// The server's level; nil until it loads (the bar shows the default meanwhile).
    @Published private(set) var notify: ChannelNotifyLevel?
    @Published private(set) var notifyError: String?
    @Published private(set) var savingNotify = false
    private var chartAttempt = 0

    /// True once the chart answered, so the list never shifts when the card arrives.
    var chartSettled: Bool { chart != .loading }

    /// A channel that has never had a fill shows no fill UI at all: no card and no Fills segment.
    var hasFillHistory: Bool {
        if case let .loaded(chart) = chart, chart.showsCard { return true }
        return false
    }

    func update(messages: [HistoryMessage]) {
        var next = timeline
        next.update(messages: messages)
        if next.events != timeline.events || next.items != timeline.items { timeline = next }
    }

    func loadChart(sessionID: String, api: (any FillChartServing)?) async {
        guard let api else {
            chart = .loaded(FillChart(buckets: [], providers: []))
            return
        }
        chartAttempt += 1
        let attempt = chartAttempt
        // The chart this channel showed last time draws at once; the request refreshes it.
        if chart == .loading, let cached = chartCache.chart(sessionID: sessionID) { chart = .loaded(cached) }
        do {
            let loaded = try await api.fillChart(sessionID: sessionID)
            guard attempt == chartAttempt, !Task.isCancelled else { return }
            chartCache.store(loaded, sessionID: sessionID)
            chart = .loaded(loaded)
        } catch {
            guard attempt == chartAttempt, !Task.isCancelled else { return }
            // A failed reload keeps a card that already loaded; only a first failure shows the error.
            if !hasFillHistory { chart = .failed }
        }
    }

    func loadNotify(sessionID: String, api: (any ChannelNotifyServing)?) async {
        guard let api, !savingNotify else { return }
        do {
            let level = try await api.channelNotifyLevel(sessionID: sessionID)
            guard !savingNotify else { return }
            notify = level
        } catch {
            // The bar keeps showing the default level; changing it reports any error inline.
        }
    }

    /// Shows the choice at once; on failure it reverts and reports inline.
    func setNotify(_ level: ChannelNotifyLevel, sessionID: String, api: (any ChannelNotifyServing)?) async {
        guard let api, !savingNotify else { return }
        let previous = notify
        notify = level
        notifyError = nil
        savingNotify = true
        defer { savingNotify = false }
        do {
            notify = try await api.setChannelNotifyLevel(level, sessionID: sessionID)
        } catch {
            notify = previous
            notifyError = String(localized: "Couldn't change notifications. Try again.")
        }
    }

    func dismissNotifyError() { notifyError = nil }
}

extension BotChannelPalette {
    /// The bot-channel colours from the design-v4 asset tokens.
    static var theme: BotChannelPalette {
        BotChannelPalette(
            signal: Theme.warn, signalSoft: Theme.signalSoft,
            critical: Theme.negative, criticalSoft: Theme.negative.opacity(0.12),
            settled: Theme.positive, live: Theme.live, liveSoft: Theme.liveSoft,
            surface: Theme.surface, hairline: Theme.line, secondary: Theme.ink2, tertiary: Theme.ink3,
            chipFill: Theme.surface2, onSignal: Theme.onAccent)
    }
}
