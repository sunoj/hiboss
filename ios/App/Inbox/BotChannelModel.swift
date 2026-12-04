// Screen state for one integration (webhook bot) channel: the event timeline, the record charts
// (one per active template; they also tell the timeline which records are active) and the boss's
// notify level. Exports BotChannelModel, RecordChartServing and the Theme palette.
// Dependencies: HibossKit BotChannelTimeline, RecordChart, ChannelNotifyServing; SwiftUI Theme.

import HibossKit
import SwiftUI

/// The record chart source; the live API and the demo both serve it.
protocol RecordChartServing: Sendable {
    func recordCharts(sessionID: String) async throws -> [RecordChart]
}

extension HibossAPI: RecordChartServing {}

@MainActor
final class BotChannelModel: ObservableObject {
    @Published private(set) var timeline = BotChannelTimeline()
    /// Stays `.loading` only until the first answer; later reloads keep the last card on screen.
    @Published private(set) var chart: RecordChartLoadState = .loading
    var chartCache: RecordChartCache = .shared
    /// The server's level; nil until it loads (the bar shows the default meanwhile).
    @Published private(set) var notify: ChannelNotifyLevel?
    @Published private(set) var notifyError: String?
    @Published private(set) var savingNotify = false
    private var chartAttempt = 0

    /// True once the charts answered, so the list never shifts when the cards arrive.
    var chartSettled: Bool { chart != .loading }

    /// A card shows for each template that has ever had a record; a load error shows in a card
    /// only where records were stamped, so an alerts-only bot never gains chart UI.
    var showsCharts: Bool {
        !chart.visibleCharts.isEmpty || (chart == .failed && timeline.hasStampedRecords)
    }

    var filters: [BotFilter] { timeline.filters(charts: chart.visibleCharts) }

    /// The segment title: a template's name, else the category word. `counts` leaves handled alerts
    /// out of Alerts; without it every loaded event counts.
    func title(_ filter: BotFilter, counts: BotFilterCounts? = nil) -> String {
        let count = (counts ?? timeline.counts)[filter]
        switch filter {
        case .all: return String(localized: "All \(count)")
        case .alerts: return String(localized: "Alerts \(count)")
        case .status: return String(localized: "Status \(count)")
        case let .records(templateID):
            return "\(timeline.name(of: templateID) ?? "") \(count.formatted())"
        }
    }

    func update(messages: [HistoryMessage]) {
        var next = timeline
        next.update(messages: messages)
        if next.events != timeline.events || next.items != timeline.items { timeline = next }
    }

    func loadChart(sessionID: String, api: (any RecordChartServing)?) async {
        guard let api else {
            show(.loaded([]))
            return
        }
        chartAttempt += 1
        let attempt = chartAttempt
        // The charts this channel showed last time draw at once; the request refreshes them.
        if chart == .loading, let cached = chartCache.charts(sessionID: sessionID) { show(.loaded(cached)) }
        do {
            let loaded = try await api.recordCharts(sessionID: sessionID)
            guard attempt == chartAttempt, !Task.isCancelled else { return }
            chartCache.store(loaded, sessionID: sessionID)
            show(.loaded(loaded))
        } catch {
            guard attempt == chartAttempt, !Task.isCancelled else { return }
            // A failed reload keeps charts that already loaded; only a first failure shows the error,
            // and records then read as status rows (no template is known to be active).
            if case .loaded = chart { return }
            show(.failed)
        }
    }

    private func show(_ state: RecordChartLoadState) {
        chart = state
        var next = timeline
        next.update(templates: state.templates ?? [])
        if next.items != timeline.items || next.templates != timeline.templates { timeline = next }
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
