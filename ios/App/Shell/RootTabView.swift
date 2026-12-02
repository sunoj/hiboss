// App shell: native tabs, one message surface, and notification deep-links.
// Exports: RootTabView switching Today / Sessions / Box / Progress.
// Dependencies: SwiftUI, HibossKit, the feature views, AppRouter, DemoLaunchRoute.

import HibossKit
import SwiftUI

struct RootTabView: View {
    @ObservedObject var inbox: InboxStore
    @ObservedObject var connection: ConnectionStore
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var progress: ProgressFeedStore
    @ObservedObject var panels: PanelsModel
    @ObservedObject var proLicense: ProLicenseStore
    @ObservedObject var proPurchase: ProPurchaseManager
    @StateObject private var joinRequests: JoinRequestsModel
    @State private var boxGridLayout = BoxGridLayout.phone
    @State private var joinRequestTarget: JoinRequestTarget?
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab = Self.launchTab
    @State private var homePath = NavigationPath()
    @State private var watchingVisible = false
    @State private var activityPath = NavigationPath()
    @State private var decisionID: MessageID?
    @State private var showingDecision = false
    @State private var todayBadgeDate = Date.distantPast
    @State private var columnDecision: MessageID?
    /// The list column's width when the window shows two columns; nil for one.
    @State private var listWidth: CGFloat?
    @State private var panelRouteNote: String?
    @State private var showsSettings = false

    init(inbox: InboxStore, connection: ConnectionStore,
         preferences: PreferencesStore, progress: ProgressFeedStore, panels: PanelsModel,
         proLicense: ProLicenseStore, proPurchase: ProPurchaseManager) {
        self.inbox = inbox
        self.connection = connection
        self.preferences = preferences
        self.progress = progress
        self.panels = panels
        self.proLicense = proLicense
        self.proPurchase = proPurchase
        _joinRequests = StateObject(wrappedValue: JoinRequestsModel { () -> (any JoinRequestServing)? in
            isDemoMode ? DemoJoinRequestsAPI.shared : connection.makeAPI()
        })
    }

    private var sessionStreamAPI: (any SessionStreamServing)? {
        if isDemoMode { return (inbox.api as? any SessionStreamServing) ?? DemoBossAPI() }
        return connection.makeAPI()
    }

    private var tabs: some View {
        let now = max(todayBadgeDate, .now)
        let nextDeadline = panels.todayDeadlines(inbox).filter { $0 > now }.min()
        return TabView(selection: $tab) {
            homeTabView(now: now)
            activityTabView
            boxTabView
            progressTabView
        }
        .task(id: nextDeadline) {
            guard let nextDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, nextDeadline.timeIntervalSinceNow)))
            } catch { return }
            todayBadgeDate = .now
        }
        .environment(\.shellConnectionStatus,
                     SettingsConnectionStatus(state: inbox.connectionState, configured: inbox.isReady))
        .environment(\.openConnectionSettings, {
            panels.closeDetail()
            showsSettings = true
        })
        .safeAreaInset(edge: .bottom) {
            if let confirmation = inbox.replyConfirmation {
                Label { Text(verbatim: confirmation) } icon: { Image(systemName: "checkmark.circle") }
                    .font(.hbCallout).foregroundStyle(Theme.positive)
                    .padding(8).frame(maxWidth: .infinity).background(.bar)
                    .accessibilityIdentifier("reply-confirmation")
            }
        }
        .task(id: inbox.replyConfirmation) {
            guard inbox.replyConfirmation != nil else { return }
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            inbox.replyConfirmation = nil
        }
    }

    private var routedTabs: some View {
        tabs
        .modifier(ThreadAttachmentPicker(store: inbox))
        .sheet(isPresented: $showsSettings) { settingsSheet }
        .task(id: router.pendingMessageID) { await openPendingMessage() }
        .onChange(of: router.pendingJoinRequest, initial: true) { openPendingJoinRequest() }
        .sheet(item: $joinRequestTarget) { target in
            NavigationStack { JoinRequestReviewView(requestID: target.id, model: joinRequests) }
        }
        .modifier(MacSigninRouting(router: router, connection: connection) {
            showsSettings = false; joinRequestTarget = nil; panels.closeDetail()
        })
        .onChange(of: connection.config) {
            joinRequests.reset()
            Task { await joinRequests.refresh() }
        }
        .task { await joinRequests.refresh() }
        .task(id: router.pendingPanel) { await openPendingPanel() }
        .alert("Panel unavailable", isPresented: Binding(
            get: { panelRouteNote != nil }, set: { if !$0 { panelRouteNote = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: panelRouteNote ?? "")
        }
    }

    var body: some View {
        routedTabs
        .environment(\.boxGridLayout, boxGridLayout)
        .onGeometryChange(for: BoxGridLayout.self) { proxy in
            let insets = proxy.safeAreaInsets
            let width = proxy.size.width + insets.leading + insets.trailing
            return BoxGridLayout.window(width: width, rail: ColumnLayout.drawsRail(
                leading: insets.leading, trailing: insets.trailing))
        } action: { boxGridLayout = $0 }
        .measuresListColumnWidth($listWidth)
        .onChange(of: scenePhase) { _, phase in
            // iOS drops the SSE while backgrounded; on return, reload history so
            // decisions that arrived (or resolved elsewhere) meanwhile show up.
            if phase == .active {
                inbox.refreshHistory()
                // A 403 is final for this connection; only pull-to-refresh asks again.
                if !joinRequests.isForbidden { Task { await joinRequests.refresh() } }
            }
            ProgressVideoPlayback.shared.sceneActive = phase == .active
        }
        .modifier(ProgressUnreadSync(progress: progress, isProgressTab: tab == Self.progressTab,
                                     latestInboxID: inbox.history.first?.id))
        .onAppear { applyDemoRoute() }
    }

    private func homeTabView(now: Date) -> some View {
        let attention = panels.todayAttention(inbox.todaySnapshot(now: now), now: now)
        let selected = columnDecision ?? attention.deckItems.first?.id
        return TwoColumnSplit(listWidth: listWidth) {
            NavigationStack(path: $homePath) {
                HomeView(
                    inbox: inbox,
                    sessionAPI: sessionStreamAPI,
                    panels: panels,
                    decisionID: $decisionID,
                    showingDecision: $showingDecision,
                    showsDecisionInline: listWidth != nil, watchingVisible: $watchingVisible
                )
                .hbReadableWidth()
                .listColumnIgnoresRail()
                .safeAreaInset(edge: .bottom) {
                    if router.pendingPanel != nil {
                        PendingStateView(title: String(localized: "Opening panel…"),
                                         onRetry: { await openPendingPanel() })
                            .padding(12).background(.bar)
                    }
                }
            }
            .environment(\.selectedDecision, listWidth != nil ? selected : nil)
        } detail: {
            TodayDecisionColumn(inbox: inbox, decisionID: selected, sessionAPI: sessionStreamAPI,
                                panels: panels, watchingVisible: watchingVisible)
        }
        .modifier(HomePanelNavigation(model: panels, path: $homePath, wide: listWidth != nil,
                                      active: tab == Self.homeTab))
        .handsOffDecision(isSplit: listWidth != nil, decisionID: $decisionID,
                          showingDecision: $showingDecision, columnDecision: $columnDecision)
        .tabItem { Label("Today", systemImage: "house") }
        .badge(attention.count)
        .tag(Self.homeTab)
    }

    private var activityTabView: some View {
        SessionsColumns(inbox: inbox, connection: connection, panels: panels, sessionAPI: sessionStreamAPI,
                        listWidth: listWidth, path: $activityPath)
        .tabItem { Label("Sessions", systemImage: "bubble.left.and.bubble.right") }
        .tag(Self.activityTab)
    }

    private var progressTabView: some View {
        ProgressFeedView(store: progress, listWidth: listWidth) { route in
            tab = Self.activityTab
            activityPath = NavigationPath([route])
        }
            .tabItem { ProgressTabLabel(hasUnread: progress.hasUnread) }
            .tag(Self.progressTab)
    }

    private var settingsSheet: some View {
        SettingsSheet(content: SettingsView(
            connection: connection,
            connectionState: inbox.connectionState,
            prefs: preferences,
            joinRequests: joinRequests,
            proLicense: proLicense,
            proPurchase: proPurchase,
            onReconnect: reconnect,
            onDecisionAlertsChanged: { inbox.setDecisionAlertsEnabled($0) },
            listWidth: listWidth.map { min($0, 295) }
        ))
    }

    private var boxTabView: some View {
        BoxColumns(api: isDemoMode ? DemoBoxAPI.shared : connection.makeAPI(), listWidth: listWidth)
            .id(BoxStore.connectionIdentity(connection.config))
        .tabItem { Label("Box", systemImage: "shippingbox") }
        .tag(Self.boxTab)
    }

    /// A tapped join-request push opens its sheet over whichever tab is showing.
    private func openPendingJoinRequest() {
        guard let target = router.takeJoinRequest() else { return }
        showsSettings = false
        panels.closeDetail()
        joinRequestTarget = target
    }

    private func reconnect() {
        guard let api = connection.makeAPI() else { return }
        inbox.start(api: api)
        progress.start(api: api)
        Task {
            if tab == Self.progressTab { await progress.refresh() } else { await progress.checkForUnread(force: true) }
        }
        Task {
            await preferences.load(api: api)
            inbox.setDecisionAlertsEnabled(preferences.decisionAlerts)
            await proLicense.sync(api: api)
        }
    }

    /// Waits for the current API, then lets the detail screen own the message fetch.
    private func openPendingMessage() async {
        guard let route = router.pendingMessage else { return }
        showsSettings = false
        joinRequestTarget = nil
        panels.closeDetail()
        for _ in 0..<AppConstants.API.notificationReadinessChecks where !inbox.isReady {
            try? await Task.sleep(for: AppConstants.API.notificationReadinessDelay)
            if Task.isCancelled { return }
        }
        await Task.yield()
        guard !Task.isCancelled else { return }
        tab = Self.activityTab
        activityPath = NavigationPath([route.messageID])
        router.finishOpening(route.messageID)
    }

    private func openPendingPanel() async {
        guard let route = router.pendingPanel else { return }
        showsSettings = false
        joinRequestTarget = nil
        tab = Self.homeTab
        homePath = NavigationPath()
        panels.closeDetail()
        panelRouteNote = nil
        if !panels.tiles.contains(where: { $0.id == route.panelID }) {
            for _ in 0..<AppConstants.API.notificationReadinessChecks where connection.config == nil {
                try? await Task.sleep(for: AppConstants.API.notificationReadinessDelay)
                if Task.isCancelled { return }
            }
        }
        let opened = await panels.openWhenLoaded(route.panelID)
        guard !Task.isCancelled, router.pendingPanel == route else { return }
        if !opened {
            homePath.append(WatchingRoute(section: .needsInput))
            panels.section = .needsInput
            panelRouteNote = String(
                localized:
            "Couldn't open this panel. Showing Needs input so you can find unanswered questions or refresh."
            )
        }
        router.finishOpening(route)
    }

    /// Screenshot / demo deep-links: open a message or a session thread.
    private func applyDemoRoute() {
        switch DemoLaunchRoute.resolve() {
        case .none:
            break
        case .open(let id):
            tab = Self.activityTab
            activityPath = NavigationPath([id])
        case .notification(let id), .notificationPreview(let id):
            router.openDemoNotification(id)
        case .session(let id, let label):
            tab = Self.activityTab
            activityPath = NavigationPath([SessionRoute(id: id, label: label)])
            router.scheduleDemoSessionTakeover()
        case .resolved:
            tab = Self.activityTab
            activityPath = NavigationPath([ResolvedRoute()])
        case .panel(let id):
            router.open(panel: PushPanelRequest(panelID: id, requestID: "demo-request"))
        case .joinRequest(let id):
            router.openJoinRequest(id: id)
        }
    }
}
