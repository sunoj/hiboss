// Main window: Today, Box, Progress, Watching, and session threads with native sidebar navigation.
// Exports: MainView rendering app-owned Panels state, attention drafts, and local session reads.
// Dependencies: SwiftUI, HibossKit, workspace surfaces, and SessionReadTracking.

import HibossKit
import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var flow: OptionFlowStore
    @ObservedObject var notificationNavigation: MessageNotificationNavigation
    @StateObject private var reply = AttentionReplyState()
    @ObservedObject var requiredInputs: RequiredInputStore
    @StateObject private var overviewStore = OverviewStore()
    @StateObject private var sessionReads: SessionReadStore
    @AppStorage(SessionPins.storageKey) private var sessionPins = SessionPins()
    private let sessionWindowIsKey: Binding<Bool>?
    @StateObject var panels: PanelsModel
    @StateObject var box: BoxBrowserStore
    @StateObject var progress: ProgressFeedStore
    @StateObject private var boxMedia: BoxBrowserMedia
    @StateObject var sessionBox: BoxBrowserStore
    private let identity: AccountAuthorization
    private let onPaired: (ConnectionConfig) -> Void
    private let previewInventory: SessionInventory?
    @State var destination: OverviewDestination = .today
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showsCompactOverview = false
    @State private var previewHistory = AttentionPreview.historyIfRequested()
    @State private var isWindowVisible = true

    private static let sidebarMinimumWidth: CGFloat = 760

    init(settings: AppSettings, flow: OptionFlowStore,
         notificationNavigation: MessageNotificationNavigation = MessageNotificationNavigation(),
         overviewStore: OverviewStore? = nil,
         requiredInputs: RequiredInputStore = RequiredInputStore(),
         initialDestination: OverviewDestination = .today,
         previewHistory: [HistoryMessage]? = AttentionPreview.historyIfRequested(),
         previewSessions: [ProjectSession]? = nil,
         boxProvider: BoxBrowserStore.Provider? = nil,
         boxStore: BoxBrowserStore? = nil, boxMedia: BoxBrowserMedia? = nil,
         progressProvider: ProgressFeedStore.Provider? = nil,
         progressStore: ProgressFeedStore? = nil,
         panelsModel: PanelsModel? = nil,
         sessionReadStore: SessionReadStore? = nil,
         sessionWindowIsKey: Binding<Bool>? = nil,
         identity: AccountAuthorization? = nil, onPaired: @escaping (ConnectionConfig) -> Void = { _ in }) {
        self.onPaired = onPaired
        let accountIdentity = identity ?? overviewStore?.identity ?? settings.identity
        self.identity = accountIdentity
        _sessionReads = StateObject(wrappedValue: sessionReadStore ?? SessionReadStore())
        self.sessionWindowIsKey = sessionWindowIsKey
        self.requiredInputs = requiredInputs
        _overviewStore = StateObject(wrappedValue: overviewStore
            ?? OverviewStore(identity: accountIdentity))
        _reply = StateObject(wrappedValue: AttentionReplyState(identity: accountIdentity))
        self.settings = settings
        self.previewInventory = previewSessions.map { SessionInventory(sessions: $0) }
        _previewHistory = State(initialValue: previewHistory)
        _destination = State(initialValue: initialDestination)
        self.flow = flow
        self.notificationNavigation = notificationNavigation
        let provider: BoxBrowserStore.Provider = boxProvider ?? {
            settings.activeClientConfig.map { MacMessageSigning.api($0) }
        }
        _box = StateObject(wrappedValue: boxStore ?? BoxBrowserStore(apiProvider: provider))
        _boxMedia = StateObject(wrappedValue: boxMedia ?? BoxBrowserMedia(apiProvider: provider, cache: .standard))
        _sessionBox = StateObject(wrappedValue: BoxBrowserStore(apiProvider: provider))
        _progress = StateObject(wrappedValue: progressStore ?? ProgressFeedStore(
            apiProvider: progressProvider ?? {
                settings.activeClientConfig.map { MacMessageSigning.api($0) }
            }))
        _panels = StateObject(wrappedValue: panelsModel ?? PanelsModel(configurationProvider: {
            guard let config = settings.activeClientConfig else {
                throw PanelClientError.notConfigured
            }
            return config
        }, messageSigner: { MacMessageSigning.current() }))
    }

    private var navigationContent: some View {
        GeometryReader { geometry in
            shell(snapshot: overviewStore.snapshot, compact: geometry.size.width < Self.sidebarMinimumWidth)
            .onAppear { adaptSidebar(to: geometry.size.width) }
            .onChange(of: geometry.size.width) { _, width in adaptSidebar(to: width) }
        }
        .frame(minWidth: 480, minHeight: 400)
        .onAppear { updateOverview() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in
            if previewHistory == nil { refresh() }
        }
        .onChange(of: notificationNavigation.target?.id, initial: true) { _, id in
            guard id != nil else { return }
            destination = .category(.all)
            showsCompactOverview = false
        }
        .onChange(of: panels.selectedTileID, initial: true) { _, id in
            guard id != nil, let next = WatchingRoute.destination(openingPanelFrom: destination) else { return }
            destination = next
            showsCompactOverview = false
        }
        // Only Watching shows the selection. One left behind would make reopening the same
        // panel (Today's "Answer…", a notification) a no-op that never navigates.
        .onChange(of: destination) { _, next in
            if next != .watching { panels.closeDetail() }
        }
        .sheet(item: $notificationNavigation.target) { target in
            NotificationMessageDetail(messageID: target.id, settings: settings, reply: reply,
                overview: overviewStore,
                onReply: flow.answer)
        }
    }
    var body: some View {
        observedContent
        .modifier(SessionReadTracking(reads: sessionReads,
            account: settings.activeClientConfig.map { SessionReadAccount(config: $0) },
            destination: destination, overview: overviewStore, windowIsKey: sessionWindowIsKey))
        .environment(\.sessionInventory, previewInventory ?? flow.sessionInventory)
        .environment(\.askFormAnswer, AskFormAnswerAction { answers, summary, id in
            await answerForm(answers, summary, for: id)
        })
        .environment(\.askDismiss, AskDismissAction { reason, id in
            await overviewStore.answer(reason.replyBody, for: id, dismissed: reason) { _, id in
                await flow.dismiss(reason, for: id)
            }
        })
        .environment(\.agentAvatars, previewHistory == nil ? flow.agentAvatars : AttentionPreview.avatars)
        .environment(\.channelAlerts, previewHistory == nil ? flow.channelAlerts : nil)
        .environment(\.panelBoxImages, previewHistory == nil ? PanelBoxImageProvider { [settings] in
            settings.activeClientConfig.map { MacMessageSigning.api($0) }
        } : nil)
        .onChange(of: settings.activeClientConfig) {
            overviewStore.accountDidChange()
            reply.reset()
            destination = .today
            showsCompactOverview = false
            box.reset()
            progress.reset()
            sessionBox.reset()
            boxMedia.reset()
            Task {
                if destination == .box { await box.refresh() }
                if destination == .progress { await progress.refresh() }
            }
        }
        .task { if flow.historyState == .idle { await flow.refreshHistory() } }
        .background(WindowVisibilityReader(isVisible: $isWindowVisible).frame(width: 0, height: 0))
        .environment(\.surfaceIsVisible, isWindowVisible)
        .columnChrome()
    }
    private var observedContent: some View {
        navigationContent
        .onChange(of: flow.historyMessages) { updateOverview() }
        .onChange(of: flow.activeMessage) { updateOverview() }
        .onChange(of: flow.connectionState) { updateOverview() }
        .onChange(of: flow.historyState) { updateOverview() }
        .onChange(of: flow.replyFeedback) { updateOverview() }
        .onChange(of: panels.hasDisplayCoverage) { updateOverview() }
        .onChange(of: panels.pendingQuestionnaires) { updateOverview() }
    }
    private func updateOverview() {
        guard let history = previewHistory else {
            overviewStore.setQuestionnaireCoverage(panels.hasDisplayCoverage
                && !panels.pendingQuestionnaires.contains(where: \.blocking))
            return
        }
        let now = Date.now
        overviewStore.update(history: history, live: nil, now: now,
            health: .live(checkedAt: now), coverageComplete: true,
            requiredInputs: history, requiredInputLoaded: true)
    }

    private func shell(snapshot: OverviewSnapshot, compact: Bool) -> some View {
        messageShell(snapshot: snapshot, compact: compact)
            .modifier(FirstRunGate(settings: settings, isPreview: previewHistory != nil, onPaired: onPaired))
            .modifier(WorkspaceToolbar(flow: flow, destination: destination,
                connection: previewHistory == nil ? flow.connectionState : .connected,
                onRefresh: refresh))
    }

    private func messageShell(snapshot: OverviewSnapshot, compact: Bool) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            overview(snapshot)
                .navigationSplitViewColumnWidth(min: 220, ideal: 244, max: 280)
        } detail: {
            if compact && showsCompactOverview {
                overview(snapshot).navigationTitle(L("Overview"))
            } else {
                destinationContent(snapshot)
                    .navigationTitle(snapshot.title(for: destination, pins: sessionPins[pinScope]))
            }
        }
        .toolbar(removing: .sidebarToggle)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if compact {
                    Button {
                        showsCompactOverview.toggle()
                    } label: {
                        Label(L("Overview"), systemImage: "square.grid.2x2")
                    }
                    .accessibilityIdentifier("overview.toggle")
                }
            }
        }
    }

    private var pinScope: String {
        if previewHistory != nil { return "demo" }
        return settings.activeClientConfig.map { SessionReadAccount(config: $0).storageKey } ?? "disconnected"
    }

    private func overview(_ snapshot: OverviewSnapshot) -> some View {
        OverviewSidebar(snapshot: snapshot, selection: destination,
            historyState: previewHistory == nil ? flow.historyState : .loaded,
            connectionState: previewHistory == nil ? flow.connectionState : .connected,
            hasLoadedHistory: previewHistory != nil || flow.historyLoadedAt != nil,
            watchingCount: panels.needsLookCount,
            unreadSessionIDs: sessionReads.unreadSessionIDs(in: snapshot),
            pinnedSessions: sessionPins[pinScope],
            onTogglePin: { sessionPins.toggle($0, in: pinScope) },
            onSelect: {
                destination = $0
                showsCompactOverview = false
                if $0 == .box {
                    box.scope = .all
                    box.project = nil
                    Task { await box.refresh() }
                }
            },
            onRefresh: refresh,
            boxScope: box.scope,
            boxScopes: AnyView(BoxCollectionsSidebar(store: box)),
            onSelectBoxScope: { box.scope = $0 })
    }

    private func destinationContent(_ snapshot: OverviewSnapshot) -> some View {
        GeometryReader { geometry in
            if destination == .box {
                BoxBrowserView(store: box, media: boxMedia)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            } else if destination == .today {
                TodayView(snapshot: snapshot, reply: reply, panels: panels, isPreview: previewHistory != nil,
                    onChoose: answer,
                    onSession: { destination = .session($0) }, onWatching: { destination = .watching })
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            } else if case let .session(id) = destination {
                sessionSurface(id: id, snapshot: snapshot)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            } else if destination == .progress {
                ProgressWorkspace(store: progress)
            } else if destination == .watching {
                WatchingView(panels: panels, isPreview: previewHistory != nil)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            } else {
                VStack(spacing: 0) {
                    OverviewContentHeader(destination: destination, snapshot: snapshot,
                        countsAvailable: previewHistory != nil || flow.historyLoadedAt != nil
                            || !snapshot.history.isEmpty)
                    Divider()
                    MainMessageSurface(snapshot: snapshot, destination: destination, flow: flow,
                        reply: reply, isPreview: previewHistory != nil, onChoose: answer)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            }
        }
    }

    private func sessionSurface(id: String, snapshot: OverviewSnapshot) -> some View {
        SessionView(context: SessionContext(id: id, snapshot: snapshot,
            inventory: previewInventory ?? flow.sessionInventory,
            pin: sessionPins[pinScope].first { $0.id == id }), flow: flow, reply: reply,
            panels: panels, box: sessionBox, media: boxMedia, isPreview: previewHistory != nil,
            onChoose: answer,
            onBox: { project in
                box.author = .all
                box.kind = nil
                box.query = ""
                box.project = project
                destination = .box
            }, onSession: { destination = .session($0) }, identityGeneration: identity.generation)
    }

    private func adaptSidebar(to width: CGFloat) {
        columnVisibility = width < Self.sidebarMinimumWidth ? .detailOnly : .all
    }

    private func answer(_ text: String, for id: MessageID) async -> ReplyFeedback? {
        await overviewStore.answer(text, for: id, using: flow.answer)
    }

    private func answerForm(_ answers: PanelValue, _ summary: String, for id: MessageID) async -> ReplyFeedback? {
        await overviewStore.answer(summary, for: id) { text, id in
            await flow.answer(text, answers: answers, for: id)
        }
    }

}
