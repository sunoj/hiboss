// Native macOS Settings shell with the pane header and save footer.
// Exports: SettingsScene.
// Dependencies: SwiftUI, AppSettings, OptionFlowStore, PairingLinkRouter, and settings panes.

import HibossKit
import SwiftUI

struct SettingsScene: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var flow: OptionFlowStore
    @ObservedObject var preferencesStore: BossPreferencesStore
    @ObservedObject var notifications: MessageNotificationStore
    @ObservedObject var proLicense: ProLicenseStore
    @ObservedObject var updater: UpdaterState
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    @ObservedObject var pairingLinks: PairingLinkRouter
    let requiredInputs: RequiredInputStore
    @ObservedObject var joinRequests: JoinRequestsModel
    let review: (String) -> Void
    let soundPlayer: any SoundPlaying

    @State private var selection: SettingsPane = .connection
    @State private var statusMessage = ""
    @State private var isConnecting = false

    init(
        settings: AppSettings,
        flow: OptionFlowStore,
        preferencesStore: BossPreferencesStore,
        notifications: MessageNotificationStore,
        requiredInputs: RequiredInputStore = RequiredInputStore(),
        updater: UpdaterState = UpdaterState(),
        proLicense: ProLicenseStore = ProLicenseStore(),
        launchAtLogin: LaunchAtLoginController = LaunchAtLoginController(),
        pairingLinks: PairingLinkRouter = PairingLinkRouter(),
        soundPlayer: any SoundPlaying = SystemSoundPlayer(),
        joinRequests: JoinRequestsModel = JoinRequestsModel { nil },
        review: @escaping (String) -> Void = { _ in },
        initialPane: SettingsPane? = nil
    ) {
        _selection = State(initialValue: initialPane ?? .restored(from: .standard))
        self.joinRequests = joinRequests
        self.review = review
        self.requiredInputs = requiredInputs
        self.settings = settings
        self.flow = flow
        self.preferencesStore = preferencesStore
        self.notifications = notifications
        self.proLicense = proLicense
        self.updater = updater
        self.launchAtLogin = launchAtLogin
        self.pairingLinks = pairingLinks
        self.soundPlayer = soundPlayer
    }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(selection: $selection, pending: joinRequests.pendingCount,
                            host: settings.activeClientConfig?.serverURL.host(),
                            status: SettingsConnectionStatus(flow.connectionState))
            Divider()
            VStack(spacing: 0) {
                Text(verbatim: selection.title)
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 44)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
                detailPane
                if selection == .connection || selection == .notifications { footer }
            }
        }
        .navigationTitle(selection.title)
        .ignoresSafeArea(.container, edges: .top)
        .background(SettingsWindowChrome(pane: selection))
        .onChange(of: selection) { _, pane in
            UserDefaults.standard.set(pane.rawValue, forKey: SettingsPane.preferenceKey)
        }
        .onChange(of: pairingLinks.tokenRequest, initial: true) { _, id in
            guard id != nil else { return }
            selection = .connection
            pairingLinks.tokenRequest = nil
        }
        .frame(width: SettingsWindowChrome.size.width, height: SettingsWindowChrome.size.height)
        .task { await loadPreferencesIfConfigured() }
        .onChange(of: pairingLinks.request?.id, initial: true) { _, id in
            if id != nil { selection = .devices }
        }
        .onChange(of: pairingLinks.activationRequest?.id, initial: true) { _, id in
            if id != nil { selection = .about }
        }
        .onChange(of: pairingLinks.devicesRequest, initial: true) { _, id in
            if id != nil {
                selection = .devices
                pairingLinks.devicesRequest = nil
            }
        }
        .sheet(item: $pairingLinks.request) { request in
            SignInThisMacSheet(settings: settings, method: .link,
                               initialLink: request.link, onSignedIn: didPair)
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        switch SettingsPreferencesLogic.selectedPane(selection) {
        case .general:
            GeneralSettingsPane(settings: settings, launchAtLogin: launchAtLogin)
        case .connection:
            ConnectionSettingsPane(
                settings: settings,
                flow: flow,
                isConnecting: isConnecting,
                reconnect: connect,
                onPairWithCode: { pairingLinks.present() }
            )
        case .devices:
            DevicesSettingsPane(settings: settings, model: joinRequests, review: review,
                onSignedIn: didPair, reconnect: reconnectStreams)
        case .notifications:
            NotificationsSettingsPane(settings: settings, preferencesStore: preferencesStore,
                notifications: notifications, soundPlayer: soundPlayer)
        case .advanced:
            SystemDoctorSettingsPane(
                settings: settings,
                flow: flow,
                preferencesStore: preferencesStore
            )
        case .about:
            AboutSettingsPane(
                updater: updater,
                proLicense: proLicense,
                api: settings.activeClientConfig.map { MacMessageSigning.api($0) },
                activationRequest: $pairingLinks.activationRequest
            )
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if isConnecting {
                ProgressView().controlSize(.small)
                Text(L("Checking connection...")).foregroundStyle(.secondary)
            } else if let error = footerError {
                Text(verbatim: error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            Spacer()
            Button(L("Save & Connect"), action: connect)
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var isBusy: Bool {
        if isConnecting { return true }
        if preferencesStore.state == .loading || preferencesStore.state == .saving { return true }
        return false
    }

    private var footerError: String? {
        if let validation = SettingsPreferencesLogic.validationMessage(for: preferencesStore.preferences) {
            return validation
        }
        if case let .failed(message) = preferencesStore.state {
            return message
        }
        return statusMessage.isEmpty ? nil : statusMessage
    }

    private func connect() {
        Task { await saveAndConnect() }
    }

    private func reconnectStreams(_ config: ConnectionConfig) {
        let api = MacMessageSigning.api(config)
        requiredInputs.connect(api)
        flow.connect(api: api)
        notifications.connect(api: api)
        Task { await proLicense.sync(api: api) }
    }

    /// A paired or signed-in device starts from the server's preferences, not local defaults.
    private func didPair(_ config: ConnectionConfig) {
        statusMessage = ""
        reconnectStreams(config)
        Task { await preferencesStore.load() }
    }

    private func loadPreferencesIfConfigured() async {
        guard settings.isConfigured, preferencesStore.state == .idle else { return }
        await preferencesStore.load()
    }

    private func saveAndConnect() async {
        guard !isBusy else { return }
        if let validation = SettingsPreferencesLogic.validationMessage(for: preferencesStore.preferences) {
            statusMessage = validation
            return
        }
        isConnecting = true
        statusMessage = ""
        defer { isConnecting = false }
        switch await settings.connect() {
        case let .failure(error):
            statusMessage = error.localizedDescription
        case let .success(config):
            reconnectStreams(config)
            await preferencesStore.save()
        }
    }
}
