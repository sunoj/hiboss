// The screen for an integration (webhook bot) session: record chart cards, the quiet hint for a
// waiting tracked-event suggestion, category filter, day-grouped event rows newest first, the
// notify bar in place of a composer, and (i) opening the channel info sheet (Notify, Tracked events).
// Exports BotChannelView; SessionMessagesView hosts it inside its navigation chrome and passes the
// session's messages and stream, so read tracking, live updates and paging stay shared.
// Dependencies: SwiftUI, HibossKit bot-channel layer and ChannelTemplatesStore, BotChannelModel,
// ChannelInfoSheet, the transcript helpers.

import HibossKit
import SwiftUI

struct BotChannelView: View {
    let route: SessionRoute
    let messages: [HistoryMessage]
    let jumpRequest: Int
    @ObservedObject var stream: SessionStreamStore
    @ObservedObject var store: InboxStore
    @StateObject private var model = BotChannelModel()
    @StateObject private var templates: ChannelTemplatesStore
    /// The open info sheet and the screen it starts on.
    @State private var info: InfoRequest?
    @State private var expanded: Set<MessageID> = []
    @State private var expandedRecords: Set<String> = []
    @State private var focusedItem: MessageID?
    /// The boss's folded/open choice per template card, as JSON `{template id: folded}`.
    @AppStorage private var storedFolds: String
    @AppStorage private var storedFilter: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.channelAlerts) private var alerts
    private static let top = "bot-channel-top"

    init(route: SessionRoute, messages: [HistoryMessage], jumpRequest: Int,
         stream: SessionStreamStore, store: InboxStore) {
        self.route = route
        self.messages = messages
        self.jumpRequest = jumpRequest
        self.stream = stream
        self.store = store
        _storedFolds = AppStorage(wrappedValue: "{}", "bot-channel.chart-folds.\(route.id)")
        _storedFilter = AppStorage(wrappedValue: BotFilter.all.rawValue, "bot-channel.filter.\(route.id)")
        _templates = StateObject(wrappedValue: ChannelTemplatesStore(
            sessionID: route.id, api: store.api as? any ChannelTemplateServing))
    }

    private var wide: Bool { sizeClass == .regular }
    /// Charts and tracked events both answered, so neither a card nor the hint pushes the list down.
    private var hasLoaded: Bool {
        (stream.didLoad || stream.usesHistory) && model.chartSettled && templates.isSettled
    }
    private var palette: BotChannelPalette { .theme }
    private var timeline: BotChannelTimeline { model.timeline }

    /// The kit's latch: two or more of alerts, status and active templates have loaded.
    private var showsFilter: Bool { timeline.showsFilter }

    /// The stored choice while its segment exists; a template that turned off falls back to All.
    private var filter: Binding<BotFilter> {
        Binding(get: {
            let stored = BotFilter(rawValue: storedFilter) ?? .all
            return showsFilter && model.filters.contains(stored) ? stored : .all
        }, set: { storedFilter = $0.rawValue })
    }

    private var folds: Binding<[String: Bool]> {
        Binding(get: {
            (try? JSONDecoder().decode([String: Bool].self, from: Data(storedFolds.utf8))) ?? [:]
        }, set: { folds in
            storedFolds = (try? JSONEncoder().encode(folds)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        })
    }

    var body: some View {
        ListStateView(
            isLoading: !hasLoaded || stream.isLoading,
            error: stream.loadError ?? stream.connectionState.detail,
            isEmpty: timeline.items.isEmpty || !model.chartSettled,
            emptyIcon: "dot.radiowaves.left.and.right",
            emptyTitle: String(localized: "No events yet"),
            emptyDetail: String(localized: "This channel has not posted yet."),
            loadingTitle: String(localized: "Loading channel…"),
            hasLoaded: hasLoaded,
            reconnecting: !stream.usesHistory && stream.connectionState != .connected,
            onRetry: { await stream.refresh() }
        ) { list }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BotChannelBar(model: model) { level in
                Task { await model.setNotify(level, sessionID: route.id, api: notifyAPI) }
            }
        }
        .onChange(of: messages, initial: true) { _, messages in model.update(messages: messages) }
        .task(id: chartRevision) { await model.loadChart(sessionID: route.id, api: chartAPI) }
        .task(id: route.id) { await model.loadNotify(sessionID: route.id, api: notifyAPI) }
        .task(id: route.id) { await templates.load() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ChannelInfoButton(hasSuggestion: !templates.waiting.isEmpty) { openInfo([]) }
            }
        }
        .sheet(item: $info) { request in infoSheet(request.path) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bot-channel")
    }

    private var chartAPI: (any RecordChartServing)? { store.api as? any RecordChartServing }
    private var notifyAPI: (any ChannelNotifyServing)? { store.api as? any ChannelNotifyServing }

    /// Reloads the charts when the bot posts (any message may be a new template's first record)
    /// and after every tracked-event change.
    private var chartRevision: String {
        "\(route.id)/\(timeline.events.first?.id.rawValue ?? "")/\(templates.revision)"
    }

    private func openInfo(_ path: [TrackedEventsRoute]) { info = InfoRequest(path: path) }

    private func infoSheet(_ path: [TrackedEventsRoute]) -> some View {
        ChannelInfoSheet(title: route.label, sessionID: route.id, channel: model, templates: templates,
                         context: TrackedEventsContext(examples: timeline.templateExamples,
                                                       events: model.chart.eventsByTemplate, palette: palette),
                         path: path) { level in
            Task { await model.setNotify(level, sessionID: route.id, api: notifyAPI) }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.top)
                    header
                    BotEarlierAlerts(sessionID: route.id, events: timeline.events, palette: palette)
                        .padding(.top, Space.xs)
                    BotChannelSections(sessionID: route.id, sections: timeline.sections(filter: filter.wrappedValue),
                                       layout: wide ? .wide : .compact, palette: palette, expanded: $expanded,
                                       expandedRecords: $expandedRecords)
                    if stream.hasEarlier { SessionEarlierEvents(stream: stream) }
                    SessionTranscriptStatus(stream: stream, isDirect: false)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xs)
            }
            .keepsThreadPosition(store.threadState(for: route.id), restore: route.focusedMessage == nil) {
                stream.readerScrolledAway()
            }
            .simultaneousGesture(threadReaderGesture(stream))
            .onChange(of: jumpRequest) { _, _ in
                store.threadState(for: route.id).readingOffset = nil
                proxy.scrollTo(Self.top, anchor: .top)
            }
            .onChange(of: stream.events) { previous, _ in
                if !previous.isEmpty, stream.isFollowingLive { proxy.scrollTo(Self.top, anchor: .top) }
            }
            .onChange(of: focusTarget, initial: true) { _, target in
                guard let target, focusedItem != target else { return }
                focusedItem = target
                expanded.insert(target)
                stream.readerScrolledAway()
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }

    @ViewBuilder private var header: some View {
        if model.showsCharts {
            RecordChartView(state: model.chart, style: wide ? .wide : .compact, palette: palette,
                            folds: wide ? nil : folds, focus: filter.wrappedValue.templateID) {
                Task { await model.loadChart(sessionID: route.id, api: chartAPI) }
            }
            .padding(.bottom, Space.s)
        }
        if let first = templates.waiting.first {
            TrackedEventsHintRow(waiting: templates.waiting, onReview: { openInfo([.template(first.id)]) },
                                 onDismiss: { templates.waiting.forEach(templates.dismissHint) })
                .padding(.bottom, Space.s)
        }
        if showsFilter {
            let counts = alerts.map { store in timeline.counts { store.isHandled($0, sessionID: route.id) } }
            BotChannelFilterBar(filters: model.filters, title: { model.title($0, counts: counts) }, selection: filter)
                .padding(.bottom, Space.xxs)
        }
    }

    /// The row holding the message a notification or link opened.
    private var focusTarget: MessageID? {
        guard let focused = route.focusedMessage else { return nil }
        return timeline.items.first { item in item.events.contains { $0.id == focused } }?.id
    }
}
