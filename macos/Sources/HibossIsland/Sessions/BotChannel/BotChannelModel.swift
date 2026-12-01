// State of one open bot channel: the event timeline, the record charts load (one per active
// template; they also tell the timeline which records are active), the per-channel notify level
// and the view filter. Exports BotChannelModel and BotNotifyState.
// Chart UI appears only for templates that have had records; segments follow the same rule.
// Dependencies: Foundation, HibossKit BotChannelTimeline, RecordChart and ChannelNotifyServing.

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
    typealias ChartLoader = @Sendable (String) async throws -> [RecordChart]

    let sessionID: String
    @Published private(set) var timeline: BotChannelTimeline
    @Published private(set) var chart: RecordChartLoadState
    @Published private(set) var notify: BotNotifyState
    @Published private(set) var storedFilter: BotFilter
    @Published var expanded: Set<MessageID> = []
    /// Record lines opened to their full message, by record id (`<message id>#<embed>`).
    @Published var expandedRecords: Set<String> = []
    /// Set once the card has been shown, so a later load error stays in the card.
    private var hadChart = false
    private let notifyService: (any ChannelNotifyServing)?
    private let chartLoader: ChartLoader?
    private let defaults: UserDefaults
    private let chartCache: RecordChartCache

    init(sessionID: String, notifyService: (any ChannelNotifyServing)?, chartLoader: ChartLoader?,
         calendar: Calendar = .autoupdatingCurrent, chart: RecordChartLoadState = .loading,
         notify: BotNotifyState = BotNotifyState(), defaults: UserDefaults = .standard,
         chartCache: RecordChartCache = .shared) {
        self.sessionID = sessionID
        self.notifyService = notifyService
        self.chartLoader = chartLoader
        self.defaults = defaults
        self.timeline = BotChannelTimeline(calendar: calendar)
        // The charts this channel showed last time draw at once; loadChart refreshes them.
        if chart == .loading, chartLoader != nil, let cached = chartCache.charts(sessionID: sessionID) {
            self.chart = .loaded(cached)
        } else {
            self.chart = chart
        }
        self.chartCache = chartCache
        self.notify = notify
        let raw = defaults.string(forKey: Self.filterKey(sessionID)) ?? ""
        self.storedFilter = BotFilter(rawValue: raw) ?? .all
        hadChart = !self.chart.visibleCharts.isEmpty
        applyTemplates()
    }

    static func filterKey(_ sessionID: String) -> String { "botChannel.filter.\(sessionID)" }

    func update(messages: [HistoryMessage]) {
        var next = timeline
        next.update(messages: messages)
        if next.events != timeline.events || next.items != timeline.items { timeline = next }
    }

    // MARK: Record charts

    /// Cards show only for templates that have had records (or after a card was shown); a load
    /// error shows in a card only where records were stamped.
    var showsChart: Bool {
        switch chart {
        case .loading: false
        case .loaded: !chart.visibleCharts.isEmpty
        case .failed: hadChart || timeline.hasStampedRecords
        }
    }

    /// The first answer is still pending: the rows wait for it, so record rows never reshuffle.
    var isChartPending: Bool { chartLoader != nil && chart == .loading }

    /// Keeps the previous state while reloading, so the cards never blink out.
    func loadChart() async {
        guard let chartLoader else { return }
        do {
            let value = try await chartLoader(sessionID)
            guard !Task.isCancelled else { return }
            if value.contains(where: \.showsCard) { hadChart = true }
            chartCache.store(value, sessionID: sessionID)
            chart = .loaded(value)
        } catch {
            guard !Task.isCancelled else { return }
            // A failed refresh keeps the last good charts on screen.
            if case .loaded = chart { return }
            chart = .failed
        }
        applyTemplates()
    }

    /// Only templates in the loaded charts are active; without charts every record reads as status.
    private func applyTemplates() {
        guard chart != .loading else { return }
        var next = timeline
        next.update(templates: chart.templates ?? [])
        if next.items != timeline.items || next.templates != timeline.templates { timeline = next }
    }

    // MARK: Filter

    var showsFilter: Bool { timeline.showsFilter }

    /// All · one per template with a card or loaded records · Alerts · Status.
    var filters: [BotFilter] { timeline.filters(charts: chart.visibleCharts) }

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

    func isRecordExpanded(_ id: String) -> Bool { expandedRecords.contains(id) }

    func setRecordExpanded(_ id: String, _ value: Bool) {
        if value { expandedRecords.insert(id) } else { expandedRecords.remove(id) }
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
