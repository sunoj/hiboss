// The screen for an integration (webhook bot) session: fill chart card, category filter,
// day-grouped event rows newest first, and the notify bar in place of a composer.
// Exports BotChannelView; SessionMessagesView hosts it inside its navigation chrome and passes the
// session's messages and stream, so read tracking, live updates and paging stay shared.
// Dependencies: SwiftUI, HibossKit bot-channel layer, BotChannelModel, the transcript helpers.

import HibossKit
import SwiftUI

struct BotChannelView: View {
    let route: SessionRoute
    let messages: [HistoryMessage]
    let jumpRequest: Int
    @ObservedObject var stream: SessionStreamStore
    @ObservedObject var store: InboxStore
    @StateObject private var model = BotChannelModel()
    @State private var expanded: Set<MessageID> = []
    @State private var focusedItem: MessageID?
    @AppStorage private var chartCollapsed: Bool
    @AppStorage private var storedFilter: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    private static let top = "bot-channel-top"

    init(route: SessionRoute, messages: [HistoryMessage], jumpRequest: Int,
         stream: SessionStreamStore, store: InboxStore) {
        self.route = route
        self.messages = messages
        self.jumpRequest = jumpRequest
        self.stream = stream
        self.store = store
        _chartCollapsed = AppStorage(wrappedValue: false, "bot-channel.chart-collapsed.\(route.id)")
        _storedFilter = AppStorage(wrappedValue: BotFilter.all.rawValue, "bot-channel.filter.\(route.id)")
    }

    private var wide: Bool { sizeClass == .regular }
    private var hasLoaded: Bool { (stream.didLoad || stream.usesHistory) && model.chartSettled }
    private var palette: BotChannelPalette { .theme }
    private var timeline: BotChannelTimeline { model.timeline }

    /// A channel that never had a fill shows no Fills segment; a failed chart load keeps it when
    /// fill events are loaded.
    private var showsFills: Bool {
        model.hasFillHistory || (model.chart == .failed && timeline.counts.fills > 0)
    }

    /// The kit's latch (two or more categories loaded), counting fills only where the Fills segment shows.
    private var showsFilter: Bool {
        let counts = timeline.counts
        let categories = [counts.alerts > 0, showsFills && counts.fills > 0, counts.status > 0].filter { $0 }.count
        return timeline.showsFilter && categories >= 2
    }

    private var filter: Binding<BotFilter> {
        Binding(get: {
            let stored = BotFilter(rawValue: storedFilter) ?? .all
            return showsFilter && (stored != .fills || showsFills) ? stored : .all
        }, set: { storedFilter = $0.rawValue })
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
            reconnecting: stream.connectionState != .connected,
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bot-channel")
    }

    private var chartAPI: (any FillChartServing)? { store.api as? any FillChartServing }
    private var notifyAPI: (any ChannelNotifyServing)? { store.api as? any ChannelNotifyServing }

    /// Reloads the chart when a newer fill arrives.
    private var chartRevision: String {
        "\(route.id)/\(timeline.events.first { $0.kind == .fill }?.id.rawValue ?? "")"
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.top)
                    header
                    BotChannelSections(sections: timeline.sections(filter: filter.wrappedValue),
                                       layout: wide ? .wide : .compact, palette: palette, expanded: $expanded)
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
                store.threadState(for: route.id).readingOffset = 0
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
        if showsFills {
            FillChartView(state: model.chart, style: wide ? .wide : .compact, palette: palette,
                          isCollapsed: wide ? nil : $chartCollapsed) {
                Task { await model.loadChart(sessionID: route.id, api: chartAPI) }
            }
            .padding(.bottom, Space.s)
        }
        if showsFilter {
            BotChannelFilterBar(counts: timeline.counts, showsFills: showsFills, selection: filter)
                .padding(.bottom, Space.xxs)
        }
    }

    /// The row holding the message a notification or link opened.
    private var focusTarget: MessageID? {
        guard let focused = route.focusedMessage else { return nil }
        return timeline.items.first { item in item.events.contains { $0.id == focused } }?.id
    }
}
