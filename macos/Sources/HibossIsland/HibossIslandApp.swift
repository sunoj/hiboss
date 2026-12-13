// Application shell wiring settings, SSE flow, menu bar, Dock, and option UI.
// Exports: HibossIslandApp, settings commands, and AppDelegate lifecycle integration.
// Dependencies: SwiftUI, AppKit, Combine, settings, flow, and panel controller.

import AppKit
import HibossKit
import Combine
import SwiftUI

@main
struct HibossIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window(productName, id: "main") {
            MainView(settings: appDelegate.settings, flow: appDelegate.flow,
                notificationNavigation: appDelegate.notificationNavigation,
                overviewStore: appDelegate.overview, requiredInputs: appDelegate.requiredInputs,
                panelsModel: appDelegate.panels, identity: appDelegate.identity,
                onPaired: appDelegate.didPair)
            .environment(\.firstRunRouter, appDelegate.pairingLinks)
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            AppWindowCommands(navigation: appDelegate.notificationNavigation,
                pairingLinks: appDelegate.pairingLinks)
        }

        Window(L("Settings"), id: "settings") {
            SettingsScene(
                settings: appDelegate.settings,
                flow: appDelegate.flow,
                preferencesStore: appDelegate.preferencesStore,
                notifications: appDelegate.notifications,
                requiredInputs: appDelegate.requiredInputs,
                updater: appDelegate.updater.state,
                proLicense: appDelegate.proLicense,
                launchAtLogin: appDelegate.launchAtLogin,
                pairingLinks: appDelegate.pairingLinks,
                joinRequests: appDelegate.joinRequests, review: appDelegate.openReview
            )
        }
        .defaultSize(width: SettingsWindowChrome.size.width, height: SettingsWindowChrome.size.height)
        .windowResizability(.contentSize)
        .commandsRemoved()
    }
}

/// Commands are evaluated at launch whether or not any window is open, so this is where the
/// scene-id opener reaches the status menu and notification routing.
private struct AppWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let navigation: MessageNotificationNavigation
    let pairingLinks: PairingLinkRouter

    var body: some Commands {
        let action = openWindow
        let _ = navigation.install { action(id: "main") }
        let _ = pairingLinks.install { action(id: "settings") }
        CommandGroup(replacing: .appSettings) {
            Button(L("Settings…")) {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let settings: AppSettings
    let preferencesStore: BossPreferencesStore
    let flow = OptionFlowStore()
    let updater = SparkleUpdater()
    let proLicense = ProLicenseStore()
    let launchAtLogin = LaunchAtLoginController()
    let notificationCenter = SystemMessageNotificationCenter()
    let notificationNavigation = MessageNotificationNavigation()
    let pairingLinks = PairingLinkRouter()
    let notifications: MessageNotificationStore
    let reviews = JoinReviewWindows()
    let joinRequests: JoinRequestsModel
    var joinRequestPolling: Task<Void, Never>?
    private var panelController: IslandPanelController?
    private(set) var statusItem: NSStatusItem?
    var identity: AccountAuthorization { settings.identity }
    let overview: OverviewStore
    let requiredInputs = RequiredInputStore()
    let panels: PanelsModel
    let lamp = LampController(port: USBLampPort())
    var cancellables: Set<AnyCancellable> = []

    override convenience init() {
        self.init(settings: AppSettings())
    }

    init(settings: AppSettings, panels: PanelsModel? = nil) {
        self.settings = settings
        let preferences = BossPreferencesStore(api: SettingsPreferencesService(settings: settings))
        preferencesStore = preferences
        notifications = MessageNotificationStore(center: notificationCenter,
            preferences: { preferences.preferences })
        joinRequests = JoinRequestsModel {
            (try? settings.connectionConfig().get()).map { MacMessageSigning.api($0) }
        }
        overview = OverviewStore(identity: settings.identity)
        self.panels = panels ?? PanelsModel(configurationProvider: { [settings] in
            guard let config = settings.activeClientConfig else { throw PanelClientError.notConfigured }
            return config
        }, messageSigner: { MacMessageSigning.current() }, autoload: false)
        super.init()
        settings.$activeClientConfig.removeDuplicates().dropFirst().sink { [weak self] config in
            self?.joinRequests.reset()
            self?.reviews.enterScope(JoinReviewWindows.scope(for: config))
        }.store(in: &cancellables)
        notifications.onHistoryChange = { [weak flow] message in
            guard let flow, !flow.historyMessages.contains(where: { $0.id == message.id }) else { return }
            flow.refreshHistoryInBackground()
        }
        overview.bind(flow: flow, inputs: requiredInputs)
        AccountAuthorization.shared.observe { [weak self] _ in
            self?.notifications.disconnect()
            self?.notificationNavigation.target = nil
            self?.reviews.closeAll()
        }.store(in: &cancellables)
    }

    /// Dock click. SwiftUI does not reopen a closed single `Window` scene here, and the Island
    /// panel counts as a visible window, so the main window opens whatever `flag` says.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notificationNavigation.openMainWindow()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["HIBOSS_ATTENTION_PREVIEW"] == nil else {
            // Screenshot runs pin one appearance. A normal launch follows the system.
            switch ProcessInfo.processInfo.environment["HIBOSS_APPEARANCE"] {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
            return
        }
        notificationCenter.onOpen = { [weak self] id in self?.notificationNavigation.open(id) }
        notificationCenter.onOpenJoinRequest = { [weak self] id in
            self?.openReview(id)
        }
        notificationCenter.start()
        Task { await notifications.prepareAuthorization() }
        observePresentationPreferences()
        panelController = IslandPanelController(flow: flow, settings: settings, overview: overview,
            preferences: preferencesStore.$preferences.eraseToAnyPublisher(),
            openMessage: { [weak self] id in self?.notificationNavigation.open(id) })
        observeJoinRequests()
        observePanels()
        observeDecisionNotices()
        lamp.start(snapshots: overview.$snapshot.eraseToAnyPublisher(),
            preferences: preferencesStore.$preferences.eraseToAnyPublisher(),
            arrivals: notifications.arrivals.eraseToAnyPublisher())
        Task { [weak self] in
            guard let self else { return }
            await settings.loadToken()
            connectIfConfigured()
        }
    }

    /// A clicked hiboss://pair link only opens the redeem sheet; the boss still confirms it.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme?.lowercased() == "hiboss" }) else { return }
        pairingLinks.receive(url)
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        false
    }

    private func connectIfConfigured() {
        if case let .success(config) = settings.connectionConfig() { didPair(config) }
    }

    /// Starts every stream for a config that was just stored; preferences come from the server.
    func didPair(_ config: ConnectionConfig) {
        let api = MacMessageSigning.api(config)
        requiredInputs.connect(api)
        flow.connect(api: api)
        notifications.connect(api: api)
        Task { await preferencesStore.load() }
        Task { await proLicense.sync(api: api) }
    }

    private func observePresentationPreferences() {
        settings.$showsInDock
            .removeDuplicates()
            .map { AppSettings.activationPolicy(showsInDock: $0) }
            .sink { NSApp.setActivationPolicy($0) }
            .store(in: &cancellables)

        settings.$showsStatusItem
            .removeDuplicates()
            .sink { [weak self] isVisible in
                self?.setStatusItemVisible(isVisible)
            }
            .store(in: &cancellables)

        flow.$connectionState
            .removeDuplicates()
            .sink { [weak self] _ in self?.refreshStatusMenu() }
            .store(in: &cancellables)

        overview.$snapshot
            .map { $0.answerability.isLoaded ? $0.today.decisions.count : nil }
            .removeDuplicates()
            .sink { [weak self] count in self?.updateStatusCount(count) }
            .store(in: &cancellables)
    }

    func setStatusItemVisible(_ isVisible: Bool) {
        guard isVisible else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.toolTip = L("HiBoss Island")
        statusItem = item
        let snapshot = overview.snapshot
        updateStatusCount(snapshot.answerability.isLoaded ? snapshot.today.decisions.count : nil)
        refreshStatusMenu()
    }

    private func updateStatusCount(_ count: Int?) {
        guard let button = statusItem?.button else { return }
        AppIdentity.configure(button, count: count)
    }

    func refreshStatusMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: flow.connectionState.label, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("Reconnect"), action: #selector(reconnect)))
        menu.addItem(menuItem(L("Open HiBoss…"), action: #selector(showMainWindow)))
        menu.addItem(menuItem(L("Settings…"), action: #selector(showPreferences)))
        menu.addItem(deviceRequestsMenuItem())
        menu.addItem(.separator())
        menu.addItem(menuItem(L("Quit HiBoss Island"), action: #selector(quit)))
        statusItem.menu = menu
    }

    func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func reconnect() {
        Task { [weak self] in
            guard let self, case let .success(config) = await settings.connect() else { return }
            let api = MacMessageSigning.api(config)
            requiredInputs.connect(api)
            flow.connect(api: api)
            notifications.connect(api: api)
            await preferencesStore.load()
            await proLicense.sync(api: api)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        lamp.stop()
        requiredInputs.disconnect()
        notifications.disconnect()
    }

    @objc private func showMainWindow() {
        notificationNavigation.openMainWindow()
    }

    @objc private func showPreferences() {
        pairingLinks.showSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
