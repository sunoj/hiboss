// App entry point: owns connection, inbox and local session read state, and gates onboarding.
// Exports: HiBossApp (@main), AppSessionView and RootView.
// Dependencies: SwiftUI, HibossKit, feature stores and views.

import HibossKit
import SwiftUI

@main
struct HiBossApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var demo = DemoSession.shared

    var body: some Scene {
        WindowGroup {
            AppSessionView().id(demo.generation)
                .refreshesSupportedOrientations()
        }
    }
}

/// One signed-in, signed-out or demo session; rebuilt from scratch when a demo starts or ends.
struct AppSessionView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var connection: ConnectionStore
    @StateObject private var inbox = InboxStore()
    @StateObject private var preferences = PreferencesStore()
    @StateObject private var progress = ProgressFeedStore(
        defaults: isLaunchDemoMode ? UserDefaults(suiteName: "hiboss.demo.progress.\(UUID())")!
            : isDemoMode ? DemoSession.sessionReadDefaults() : .standard
    )
    @StateObject private var proLicense: ProLicenseStore
    @StateObject private var proPurchase: ProPurchaseManager

    init() {
        let conn = DemoPairingRedemption.makeConnection() ?? ConnectionStore()
        let license = ProLicenseStore(
            storage: isDemoMode ? EphemeralProStorage() : KeychainStore(account: AppConstants.Storage.proLicenseKeychainAccount)
        )
        _connection = StateObject(wrappedValue: conn)
        _proLicense = StateObject(wrappedValue: license)
        _proPurchase = StateObject(wrappedValue: ProPurchaseManager(proLicense: license) {
            isDemoMode ? nil : conn.makeAPI()
        })
    }

    var body: some View {
        RootView(
            connection: connection,
            inbox: inbox,
            preferences: preferences,
            progress: progress,
            proLicense: proLicense,
            proPurchase: proPurchase
        )
            .task { await connection.restore() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, connection.isRestoring, !connection.isConfigured {
                    Task { await connection.restore() }
                }
            }
            .preferredColorScheme(isLaunchDemoMode ? DemoAppearance.colorScheme : nil)
            .onOpenURL { url in
                if let id = PanelWidgetLink.panelID(in: url) {
                    AppRouter.shared.open(panel: PushPanelRequest(panelID: id, requestID: nil))
                    return
                }
                if let id = DecisionActivityRoute.messageID(in: url) {
                    AppRouter.shared.open(messageID: id)
                    return
                }
                // A Mac's sign-in QR code scanned with the Camera opens Sign in a Mac, not Today. A
                // signed-out phone cannot approve, and a link kept for later would pop up stale.
                if connection.isConfigured || isDemoMode, AppRouter.shared.open(url: url) { return }
                PairingLinkInbox.shared.receive(url)
                if connection.isConfigured { PairingLinkInbox.shared.discard() }
            }
    }
}

struct RootView: View {
    @State private var showsClientNotice = false
    @State private var finishingPairing = false
    @ObservedObject private var authorization = AccountAuthorization.shared
    @ObservedObject private var demo = DemoSession.shared
    @State private var generation = DemoSession.shared.generation
    @StateObject private var connectedPanels = ConnectedPanelsStore()
    @StateObject private var reads = SessionReadStore(
        defaults: isLaunchDemoMode ? UserDefaults(suiteName: "hiboss.demo.reads.\(UUID())")!
            : isDemoMode ? DemoSession.sessionReadDefaults() : .standard
    )
    @ObservedObject var connection: ConnectionStore
    @ObservedObject var inbox: InboxStore
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var progress: ProgressFeedStore
    @ObservedObject var proLicense: ProLicenseStore
    @ObservedObject var proPurchase: ProPurchaseManager

    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.environment["HIBOSS_DEMO_SHARE"]?.isEmpty == false {
                DemoShareHost()
            } else {
                connectedRoot
            }
            #else
            connectedRoot
            #endif
        }
        .onChange(of: connection.config) { _, config in
            activateReads()
            if config != nil { PairingLinkInbox.shared.discard() }
            showsClientNotice = config != nil && connection.clientExchangeNotice != nil
            guard !isDemoMode else { return }
            preferences.connectionDidChange()
            if config != nil, let api = connection.makeAPI() {
                startConnectedServices(api)
            } else {
                inbox.stop()
                progress.stop()
                connectedPanels.stop()
            }
        }
        .alert("Device token notice", isPresented: $showsClientNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: connection.clientExchangeNotice ?? "")
        }
        .onAppear(perform: startInitialServices)
        .environmentObject(reads)
        .environment(\.unreadSessionIDs, reads.unreadSessionIDs(messages: inbox.history))
        .environment(\.needsYouSessionIDs,
                     Set(inbox.todaySnapshot(now: .now).sessionDirectory.needsYou.map(\.id)))
        .environment(\.agentAvatars, inbox.agentAvatars)
        .environment(\.channelAlerts, inbox.channelAlerts)
        .environment(\.panelBoxImages, PanelBoxImageProvider { [inbox] in inbox.api as? any PanelBoxImageLoading })
    }

    private var connectedRoot: some View {
        Group {
            if generation != demo.generation {
                // The session a demo enter or exit replaced renders nothing until it is torn
                // down, so its ConnectView cannot take a held pairing link.
                Color.clear
            } else if isDemoMode && ProcessInfo.processInfo.environment["HIBOSS_DEMO_ACTIVITY"] == "1" {
                DemoActivityStateView()
            } else if connection.isRestoring && isDemoMode
                && ProcessInfo.processInfo.environment["HIBOSS_DEMO_RESTORE_DELAY_MS"]?.isEmpty == false {
                restoringView
            } else if isDemoMode && ProcessInfo.processInfo.environment["HIBOSS_DEMO_ONBOARDING"] == "1" {
                ConnectView(connection: connection)
            } else if !isDemoMode,
                      finishingPairing || (!connection.isConfigured && !connection.isRestoring) {
                ConnectView(connection: connection, onPairingChanged: { finishingPairing = $0 })
            } else if isDemoMode || connection.isConfigured {
                RootTabView(
                    inbox: inbox,
                    connection: connection,
                    preferences: preferences,
                    progress: progress,
                    panels: connectedPanels.model,
                    proLicense: proLicense,
                    proPurchase: proPurchase
                )
                .modifier(ProjectInventoryModifier(api: inbox.api as? any SessionsServing,
                                                   refreshRequested: inbox.isRefreshing))
                .id("\(BoxStore.connectionIdentity(connection.config))/\(authorization.generation)")
                .safeAreaInset(edge: .top, spacing: 0) {
                    if demo.isActive { DemoExitBar(onExit: exitDemo) }
                }
                .environment(\.exitDemo, demo.isActive ? exitDemo : nil)
            } else {
                restoringView
            }
        }
    }

    /// Stops every demo service before the session removes what the demo left behind.
    private func exitDemo() {
        inbox.stop()
        progress.stop()
        connectedPanels.stop()
        Task { await demo.exit() }
    }

    private func startInitialServices() {
        activateReads()
        if isDemoMode {
            if !DemoDelay.isHeld("PREFERENCES") { preferences.loadDemo() }
            let flags = ProcessInfo.processInfo.environment
            if flags["HIBOSS_DEMO_PREFERENCES_DELAY_MS"]?.isEmpty == false
                || flags["HIBOSS_DEMO_PREFERENCES_SAVE_DELAY_MS"]?.isEmpty == false {
                Task { await preferences.load(api: DemoPreferencesAPI.make()) }
            }
            inbox.setDecisionAlertsEnabled(preferences.decisionAlerts)
            if ProcessInfo.processInfo.environment["HIBOSS_DEMO_CONNECTION"] != "disconnected" {
                let demo = DemoBossAPI()
                inbox.start(api: demo)
                connectedPanels.start(api: DemoPanelServices.make())
            }
            progress.start(api: DemoProgressAPI())
            Task { await progress.checkForUnread(force: true) }
        } else if connection.isConfigured, let api = connection.makeAPI() {
            startConnectedServices(api)
        }
        if !isDemoMode {
            proPurchase.start()
        }
    }

    private func activateReads() {
        let config = isDemoMode
            ? ConnectionConfig(serverURL: URL(string: "https://demo.hiboss.invalid")!, bossToken: "demo")
            : connection.config
        let baseline = isDemoMode && ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSION_READS"] == "1"
            ? DemoSessionReads.baseline : Date.now
        let account = config.map(SessionReadAccount.init(config:))
        reads.activate(account, now: baseline)
        let progressBaseline = isDemoMode
            && ProcessInfo.processInfo.environment["HIBOSS_DEMO_PROGRESS_UNREAD"] == "1"
            ? Date.now.addingTimeInterval(-3600) : Date.now
        progress.activateAccount(account, now: progressBaseline)
    }

    private var restoringView: some View {
        PendingStateView(
            title: String(localized: "Restoring your connection…"), showsPlaceholder: true,
            onRetry: { await connection.restore() }
        ).padding(16)
    }

    /// Start message loading immediately; preferences are not on the critical
    /// path for notification deep-links and may require a separate network round trip.
    private func startConnectedServices(_ api: HibossAPI) {
        inbox.setDecisionAlertsEnabled(preferences.decisionAlerts)
        inbox.start(api: api)
        connectedPanels.start(config: connection.config,
                              messageSigner: { [weak connection] in connection?.messageSigner })
        progress.start(api: api)
        Task { await progress.checkForUnread(force: true) }
        let shouldPrompt = !finishingPairing && !FirstRunNotificationPermission.wasDeferred
        Task {
            await preferences.load(api: api)
            inbox.setDecisionAlertsEnabled(preferences.decisionAlerts)
            await proLicense.sync(api: api)
            if shouldPrompt { PushManager.shared.promptIfNeeded() }
        }
    }
}

private final class EphemeralProStorage: TokenRemoving, @unchecked Sendable {
    private var value: String?
    func read() throws -> String? { value }
    func write(_ token: String) throws { value = token }
    func delete() throws { value = nil }
}
