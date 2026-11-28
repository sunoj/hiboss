// Home content: the attention surface, the only Home view that observes the stores.
// Exports: HomeContent; its store-driven redraws stay below the shell's refresh action.
// Dependencies: SwiftUI, InboxStore, AttentionModel, TodayDeck, and PanelsModel.

import HibossKit
import SwiftUI

struct HomeContent: View {
    @ObservedObject var inbox: InboxStore
    @ObservedObject var panels: PanelsModel
    @Binding var actionNote: String?
    @Binding var decisionID: MessageID?
    @Binding var showingDecision: Bool
    @Binding var sessionRoute: SessionRoute?
    @Environment(\.projectSessions) private var inventory
    @Environment(\.openConnectionSettings) private var openSettings
    @State private var hasCompletedCoverage = false
    let isSplit: Bool
    @State private var dismissed: Set<MessageID> = []
    @State private var isWidePortrait = false
    @State private var showsReceipt = false

    var body: some View {
        content
            .onGeometryChange(for: Bool.self) {
                $0.size.width >= 550 && $0.size.height > $0.size.width
            } action: { isWidePortrait = $0 }
            .onChange(of: attentionStatus == nil, initial: true) { _, complete in
                if complete {
                    hasCompletedCoverage = true
                    StartupLog.record("Today settled")
                }
            }
            .onChange(of: inbox.didLoad) { _, loaded in
                if !loaded { hasCompletedCoverage = false }
            }
            .sheet(isPresented: Binding(
                get: { panels.selectedTile != nil },
                set: { if !$0 { panels.closeDetail() } }
            )) {
                if let tile = panels.selectedTile { HomePanelDetail(tile: tile, model: panels) }
            }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(spacing: 0) {
                TimelineView(HomeRefreshSchedule(deadlines: panels.todayDeadlines(inbox))) { context in
                    todayContent(now: context.date)
                }
            }
            .padding(.bottom, Space.m)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CompactRefreshNotice(isRefreshing: isRefreshingKnownContent && !connectionLost,
                                 error: nil,
                                 title: attentionStatus ?? String(localized: "Refreshing…"),
                                 onRetry: { await retryCoverage() },
                                 statusIdentifier: "home-connection-status", revealsWhenSlow: true)
        }
    }

    private func todayContent(now: Date) -> some View {
        let today = inbox.todaySnapshot(now: now, coverageComplete: attentionStatus == nil)
        let attention = panels.todayAttention(today, now: now)
        let allClear = TodayPanelCoverage.showsAllClear(
            noDecisions: today.decisions.isEmpty,
            requiredInputsCurrent: inbox.hasLiveRequiredSnapshot,
            questionnairesCurrent: panels.hasQuestionnaireDisplayCoverage,
            panelsLoaded: panels.loadState == .loaded,
            questionnairesPending: !attention.questionnaires.isEmpty,
            connected: !connectionLost && inbox.connectionState == .connected)
        let missed = missedDecisions(now: now)
        let firstRun = allClear && inbox.didLoad && inbox.history.isEmpty
            && panels.tiles.isEmpty && inventory.isEmpty
        let results = !today.working.isEmpty || !today.delivered.isEmpty
        return VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                TodayHeader(requestCount: attention.count, working: today.working.count,
                            missed: missed.count, allClear: allClear, firstRun: firstRun,
                            checking: !blocksCoverage && attention.count == 0 && !allClear)
                connectionRow
                if firstRun { TodayWelcome(onSettings: openSettings) }
                ForEach(missed) { message in
                    TodayMissedDecision(message: message, settlement: inbox.settlement(for: message.id),
                                        dismiss: { _ = dismissed.insert(message.id) },
                                        openSession: { sessionRoute = SessionRoute(message: message) })
                }
                decisions(attention, allClear: allClear, firstRun: firstRun)
            }
            .padding(.horizontal, Space.m)
            if !panels.tiles.isEmpty { TodayWatchingSummary(model: panels) }
            if results { TodayResults(snapshot: today, limit: isSplit ? .max : (isWidePortrait ? 5 : 4)) }
        }
    }

    @ViewBuilder
    private func decisions(_ attention: HomeAttentionSnapshot, allClear: Bool, firstRun: Bool) -> some View {
        let items = attention.deckItems
        if !firstRun {
            if isSplit, !items.isEmpty {
                Text("Your call").hbSectionHeader()
                TodayDecisionRows(items: items, onOpenDecision: openDecision)
            } else if !isSplit {
                TodayDeck(items: items, inbox: inbox, offline: inbox.connectionState != .connected,
                          wide: isWidePortrait, open: openDecision, openSession: { sessionRoute = $0 },
                          reportError: { actionNote = $0 }, showsReceipt: $showsReceipt)
            }
            if !showsReceipt, allClear || (attention.count == 0 && !blocksCoverage) {
                TodayVerdict(allClear: allClear, compact: isSplit, wide: isWidePortrait,
                             status: attentionStatus)
            }
            ForEach(attention.questionnaires) { request in
                TodayQuestionnaireRow(request: request, open: { openPanel(request.panelId) })
            }
        }
    }

    @ViewBuilder private var connectionRow: some View {
        if connectionLost || inbox.connectionState == .connecting
            || (hasCoverageFailure && !isRefreshingKnownContent), let attentionStatus {
            TodayConnectionRow(state: inbox.connectionState, status: attentionStatus,
                               checkedAt: inbox.historyCheckedAt, retry: connectionRetry,
                               offersSettings: !inbox.isReady)
        }
    }

    private var connectionRetry: (() async -> Void)? {
        guard inbox.isReady, inbox.connectionState != .disconnected, inbox.connectionState != .connecting else { return nil }
        return { await retryCoverage() }
    }

    private func missedDecisions(now: Date) -> [HistoryMessage] {
        var seen: Set<MessageID> = []
        return (inbox.requiredInputs + inbox.history).filter { message in
            guard message.isDecision, MessagePriority(raw: message.priority) == .critical,
                  let deadline = message.expirationDate, deadline <= now,
                  !dismissed.contains(message.id), seen.insert(message.id).inserted else { return false }
            if let settlement = inbox.settlement(for: message.id) { return settlement.isAutoDefault }
            return message.metadata?.isExpired == true || message.status == "expired"
        }
    }

    private func openDecision(_ id: MessageID) {
        decisionID = id
        showingDecision = true
    }

    /// Nothing more will load until the boss acts: not connected, or a check failed.
    private var blocksCoverage: Bool { !inbox.isReady || hasCoverageFailure }

    /// A dead connection cannot vouch for an earlier check, which a reconnect attempt may
    /// have marked complete during its brief connected state.
    private var connectionLost: Bool {
        !inbox.isReady || HomeConnectionStatus.isFailure(inbox.connectionState)
    }

    private var isRefreshingKnownContent: Bool {
        hasCompletedCoverage && (inbox.isRefreshing || inbox.requiredInputRefreshing
            || panels.isRefreshing || (!hasCoverageFailure && attentionStatus != nil))
    }

    var attentionStatus: String? {
        if !inbox.isReady { return String(localized: "Not connected") }
        if let connectionNotice = HomeConnectionStatus.notice(for: inbox.connectionState) {
            return connectionNotice
        }
        if let error = inbox.requiredInputError ?? inbox.loadError
            ?? panels.questionnaireError ?? panels.failureMessage {
            if !inbox.requiredInputs.isEmpty || !panels.visibleTiles.isEmpty {
                let failure = String(
                    localized: "Couldn't check all requests. Showing earlier results. \(error)")
                return namedFailure(failure)
            }
            return namedFailure(String(localized: "Couldn't check all requests. \(error)"))
        }
        let sources = outstandingSources
        guard !sources.isEmpty else { return nil }
        return String(localized: "Waiting for: \(sources.formatted(.list(type: .and))).")
    }

    private func namedFailure(_ failure: String) -> String {
        let sources = outstandingSources.formatted(.list(type: .and))
        let waiting = String(localized: "Waiting for: \(sources).")
        return waiting + " " + failure
    }

    private var outstandingSources: [String] {
        var sources: [String] = []
        if !inbox.requiredInputReady { sources.append(String(localized: "Requests connection")) }
        else if !inbox.hasCompleteRequiredInputs { sources.append(String(localized: "Requests")) }
        if !inbox.didLoad || inbox.isRefreshing || inbox.loadError != nil {
            sources.append(String(localized: "Messages"))
        }
        if panels.loadState != .loaded || panels.isRefreshing
            || TodayPanelCoverage.isPending(
                panelIDs: panels.tiles.map(\.id),
                questionnairePanelIDs: Set(panels.pendingQuestionnaires.map(\.panelId)),
                covered: { id in panels.tiles.first { $0.id == id }.map(panels.hasPanelCoverage(for:)) ?? true }) {
            sources.append(String(localized: "Panels"))
        }
        if !panels.hasCompleteQuestionnaires || panels.questionnaireError != nil {
            sources.append(String(localized: "Questionnaires"))
        }
        return sources
    }

    private var hasCoverageFailure: Bool {
        inbox.requiredInputError != nil || inbox.loadError != nil
            || panels.questionnaireError != nil || panels.failureMessage != nil
            || HomeConnectionStatus.isFailure(inbox.connectionState)
    }

    private func retryCoverage() async {
        if inbox.connectionState != .connected { inbox.retryConnection() }
        else { inbox.retryRequiredInputConnection() }
        async let messages: Void = inbox.refresh()
        async let wall: Void = panels.retryLoading()
        _ = await (messages, wall)
    }

    private func openPanel(_ id: String) {
        guard panels.tiles.contains(where: { $0.id == id }) else {
            actionNote = String(localized: "This panel isn't available yet. Pull to refresh and try again.")
            return
        }
        panels.open(id)
    }

}
