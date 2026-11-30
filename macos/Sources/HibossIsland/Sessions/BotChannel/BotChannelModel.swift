// State of one open bot channel: the event timeline, the fill chart load, the per-channel notify
// level and the view filter. Exports BotChannelModel and BotNotifyState.
// Fill UI appears only for a channel that has had fills; the Fills segment follows the same rule.
// Dependencies: Foundation, HibossKit BotChannelTimeline, FillChart and ChannelNotifyServing.

import Foundation
import HibossKit

/// The Notify popup: the server level, whether it has loaded, and an inline error.
struct BotNotifyState: Equatable {
    var level: ChannelNotifyLevel = .default
    var isLoaded = false
    var isSaving = false
    var error: String?
}

@MainActor
final class BotChannelModel: ObservableObject {
    typealias ChartLoader = @Sendable (String) async throws -> FillChart

    let sessionID: String
    @Published private(set) var timeline: BotChannelTimeline
    @Published private(set) var chart: FillChartLoadState
    @Published private(set) var notify: BotNotifyState
    @Published private(set) var storedFilter: BotFilter
    @Published var expanded: Set<MessageID> = []
    /// Set once the card has been shown, so a later load error stays in the card.
    private var hadChart = false
    private let notifyService: (any ChannelNotifyServing)?
    private let chartLoader: ChartLoader?
    private let defaults: UserDefaults
    private let chartCache: FillChartCache

    init(sessionID: String, notifyService: (any ChannelNotifyServing)?, chartLoader: ChartLoader?,
         calendar: Calendar = .autoupdatingCurrent, chart: FillChartLoadState = .loading,
         notify: BotNotifyState = BotNotifyState(), defaults: UserDefaults = .standard,
         chartCache: FillChartCache = .shared) {
        self.sessionID = sessionID
        self.notifyService = notifyService
        self.chartLoader = chartLoader
        self.defaults = defaults
        self.timeline = BotChannelTimeline(calendar: calendar)
        // The chart this channel showed last time draws at once; loadChart refreshes it.
        if chart == .loading, chartLoader != nil, let cached = chartCache.chart(sessionID: sessionID) {
            self.chart = .loaded(cached)
        } else {
            self.chart = chart
        }
        self.chartCache = chartCache
        self.notify = notify
        let raw = defaults.string(forKey: Self.filterKey(sessionID)) ?? ""
        self.storedFilter = BotFilter(rawValue: raw) ?? .all
        if case let .loaded(value) = self.chart, value.showsCard { hadChart = true }
    }

    static func filterKey(_ sessionID: String) -> String { "botChannel.filter.\(sessionID)" }

    func update(messages: [HistoryMessage]) {
        var next = timeline
        next.update(messages: messages)
        if next.events != timeline.events || next.items != timeline.items { timeline = next }
    }

    // MARK: Fill chart

    /// The card shows only for a channel that has had fills (or whose card was already shown).
    var showsChart: Bool {
        switch chart {
        case .loading: false
        case let .loaded(value): value.showsCard
        case .failed: hadChart || timeline.counts.fills > 0
        }
    }

    /// Keeps the previous state while reloading, so the card never blinks out.
    func loadChart() async {
        guard let chartLoader else { return }
        do {
            let value = try await chartLoader(sessionID)
            guard !Task.isCancelled else { return }
            if value.showsCard { hadChart = true }
            chartCache.store(value, sessionID: sessionID)
            chart = .loaded(value)
        } catch {
            guard !Task.isCancelled else { return }
            // A failed refresh keeps the last good chart on screen.
            if case .loaded = chart { return }
            chart = .failed
        }
    }

    // MARK: Filter

    var showsFilter: Bool { timeline.showsFilter }

    /// All, Alerts and Status always; Fills only for a channel with fills.
    var filters: [BotFilter] {
        let hasFills = timeline.counts.fills > 0 || showsChart
        return BotFilter.allCases.filter { $0 != .fills || hasFills }
    }

    var filter: BotFilter {
        showsFilter && filters.contains(storedFilter) ? storedFilter : .all
    }

    func select(_ filter: BotFilter) {
        storedFilter = filter
        defaults.set(filter.rawValue, forKey: Self.filterKey(sessionID))
    }

    var sections: [BotDaySection] { timeline.sections(filter: filter) }

    func isExpanded(_ id: MessageID) -> Bool { expanded.contains(id) }

    func setExpanded(_ id: MessageID, _ value: Bool) {
        if value { expanded.insert(id) } else { expanded.remove(id) }
    }

    // MARK: Notify

    func loadNotify() async {
        guard let notifyService, !notify.isLoaded else { return }
        do {
            let level = try await notifyService.channelNotifyLevel(sessionID: sessionID)
            guard !notify.isSaving else { return }
            notify.level = level
            notify.isLoaded = true
        } catch {
            if !Task.isCancelled { notify.error = L("Couldn't load the notify setting.") }
        }
    }

    /// Shows the choice at once; reverts it and explains inline when the server refuses.
    func setNotify(_ level: ChannelNotifyLevel) async {
        guard let notifyService, level != notify.level, !notify.isSaving else { return }
        let previous = notify.level
        notify = BotNotifyState(level: level, isLoaded: notify.isLoaded, isSaving: true, error: nil)
        do {
            let stored = try await notifyService.setChannelNotifyLevel(level, sessionID: sessionID)
            notify = BotNotifyState(level: stored, isLoaded: true, isSaving: false, error: nil)
        } catch {
            notify = BotNotifyState(level: previous, isLoaded: notify.isLoaded, isSaving: false,
                                    error: L("Couldn't change notifications. Try again."))
        }
    }

    var canChangeNotify: Bool { notifyService != nil && !notify.isSaving }
}
