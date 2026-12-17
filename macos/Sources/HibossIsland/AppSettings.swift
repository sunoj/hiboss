// Persists connection and presentation preferences, with tokens in Keychain.
// Exports: AppSettings and OptionPresentationMode.
// Dependencies: HibossKit keychain/config, AppKit activation policy, UserDefaults, and Combine.

import AppKit
import Combine
import Foundation
import HibossKit

enum OptionPresentationMode: String, CaseIterable, Identifiable, Sendable {
    case island
    case window

    var id: String { rawValue }

    var label: String {
        switch self {
        case .island: L("Island")
        case .window: L("Window")
        }
    }
}

enum OptionDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case island
    case window
    case banner

    var id: String { rawValue }

    var label: String {
        switch self {
        case .island: L("Island")
        case .window: L("Window")
        case .banner: L("Banner")
        }
    }
}

extension OptionDisplayMode {
    init(presentationMode: OptionPresentationMode) {
        switch presentationMode {
        case .island: self = .island
        case .window: self = .window
        }
    }

    var presentationMode: OptionPresentationMode {
        switch self {
        case .island: .island
        case .window: .window
        case .banner: .window
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    let identity = AccountAuthorization.shared
    @Published var serverAddress: String
    @Published var bossToken: String
    @Published var deviceLabel = Host.current().localizedName ?? "Mac" // i18n-exempt: fallback device name stored and sent to the server
    @Published private(set) var clientExchangeNotice: String?
    @Published private(set) var activeClientConfig: ConnectionConfig? {
        willSet {
            if let newValue { identity.connect(newValue) }
            // Sign-out or another account: the last account's channel charts must not draw.
            if activeClientConfig != nil, newValue != activeClientConfig { RecordChartCache.shared.removeAll() }
        }
    }
    /// Set once the stored token has been read, so a signed-in launch never flashes first run.
    @Published private(set) var hasLoadedToken = false
    private var authorizationObservation: AnyCancellable?
    @Published var presentationMode: OptionPresentationMode {
        didSet { defaults.set(presentationMode.rawValue, forKey: AppConstants.Storage.presentationMode) }
    }
    @Published var optionDisplayMode: OptionDisplayMode {
        didSet {
            defaults.set(optionDisplayMode.rawValue, forKey: Self.optionDisplayModeKey)
            presentationMode = optionDisplayMode.presentationMode
        }
    }
    @Published var showsStatusItem: Bool {
        didSet { defaults.set(showsStatusItem, forKey: AppConstants.Storage.showsStatusItem) }
    }
    @Published var showsInDock: Bool {
        didSet { defaults.set(showsInDock, forKey: Self.showsInDockKey) }
    }
    @Published var playsSound: Bool {
        didSet { defaults.set(playsSound, forKey: AppConstants.Storage.playsSound) }
    }
    @Published var prioritySounds: [MessagePriority: OptionSound] {
        didSet { persistPrioritySounds() }
    }

    private let defaults: UserDefaults
    private(set) lazy var islandDrop = IslandDropPreference(defaults: defaults)
    private let keychain: any TokenStoring
    private let clientsAPI: (ConnectionConfig) -> any BossClientsServing
    private let redeemer: any PairingRedeeming
    private let signerStore: any MessageSignerStoring
    private let pairingKey: () -> PendingSecureEnclaveSigner?
    private static let optionDisplayModeKey = "hiboss.optionDisplayMode"
    private static let showsInDockKey = "hiboss.showsInDock"
    private static let prioritySoundsKey = "hiboss.prioritySounds"

    init(
        defaults: UserDefaults = .standard,
        keychain: any TokenStoring = KeychainStore(),
        clientsAPI: @escaping (ConnectionConfig) -> any BossClientsServing = { HibossAPI(config: $0) },
        redeemer: any PairingRedeeming = PairingRedeemClient(),
        signerStore: (any MessageSignerStoring)? = nil
    ) {
        self.defaults = defaults
        self.keychain = keychain
        self.clientsAPI = clientsAPI
        self.redeemer = redeemer
        // The real signing key follows the real token store; any other token store gets a memory one.
        self.signerStore = signerStore ?? (keychain is KeychainStore ? MacMessageSigning.store : MemorySignerStore())
        if keychain is KeychainStore {
            pairingKey = { MacMessageSigning.pairingKey() }
        } else {
            pairingKey = { nil }
        }
        serverAddress = defaults.string(forKey: AppConstants.Storage.serverURL) ?? ""
        bossToken = ""
        let storedPresentationMode = OptionPresentationMode(
            rawValue: defaults.string(forKey: AppConstants.Storage.presentationMode) ?? ""
        ) ?? .island
        presentationMode = storedPresentationMode
        optionDisplayMode = OptionDisplayMode(
            rawValue: defaults.string(forKey: Self.optionDisplayModeKey) ?? ""
        ) ?? OptionDisplayMode(presentationMode: storedPresentationMode)
        let storedShowsStatusItem = defaults.object(forKey: AppConstants.Storage.showsStatusItem) == nil
            ? true
            : defaults.bool(forKey: AppConstants.Storage.showsStatusItem)
        showsStatusItem = storedShowsStatusItem
        // Preserve the existing launch policy until a Dock preference is explicitly saved.
        showsInDock = defaults.object(forKey: Self.showsInDockKey) == nil
            ? storedPresentationMode == .window || !storedShowsStatusItem
            : defaults.bool(forKey: Self.showsInDockKey)
        playsSound = defaults.object(forKey: AppConstants.Storage.playsSound) == nil
            ? true
            : defaults.bool(forKey: AppConstants.Storage.playsSound)
        prioritySounds = Self.loadPrioritySounds(from: defaults)
        authorizationObservation = AccountAuthorization.shared.observe { [weak self] _ in
            if AccountAuthorization.shared.hasRejectedAccount { self?.activeClientConfig = nil }
        }
    }

    static func activationPolicy(showsInDock: Bool) -> NSApplication.ActivationPolicy {
        showsInDock ? .regular : .accessory
    }

    func loadToken() async {
        let keychain = keychain
        let storedToken = try? await Task.detached(priority: .userInitiated) {
            try keychain.read()
        }.value
        let candidate = try? makeConnectionConfig(
            serverAddress: serverAddress, bossToken: storedToken ?? ""
        ).get()
        bossToken = storedToken ?? ""
        activeClientConfig = candidate
        hasLoadedToken = true
    }

    /// First run, or a rejected account: nothing to connect with until the boss pairs.
    var needsSignIn: Bool { hasLoadedToken && activeClientConfig == nil }

    var isConfigured: Bool {
        switch connectionConfig() {
        case .success: true
        case .failure: false
        }
    }

    func connectionConfig() -> Result<ConnectionConfig, SettingsError> {
        makeConnectionConfig(serverAddress: serverAddress, bossToken: bossToken)
    }

    /// Only a changed credential/server is a manual login; routine reconnects retain the token.
    func connect() async -> Result<ConnectionConfig, Error> {
        do {
            let candidate = try connectionConfig().get()
            let api = clientsAPI(candidate)
            let isStoredConnection = try keychain.read() == candidate.bossToken
                && defaults.string(forKey: AppConstants.Storage.serverURL) == candidate.serverURL.absoluteString
            let accepted: ConnectionConfig
            var notice = clientExchangeNotice
            if isStoredConnection {
                try await api.verifyConnection()
                accepted = candidate
            } else {
                let login = try await ManualClientLogin.exchange(
                    config: candidate, kind: .macos, label: deviceLabel, api: api
                )
                accepted = login.config
                notice = login.notice
            }
            // A typed token was never bound to this Mac's key; drop it before the token changes.
            if !isStoredConnection { try MacMessageSigning.replace(with: nil, in: signerStore) }
            try keychain.write(accepted.bossToken)
            defaults.set(accepted.serverURL.absoluteString, forKey: AppConstants.Storage.serverURL)
            bossToken = accepted.bossToken
            clientExchangeNotice = notice
            activeClientConfig = accepted
            return .success(accepted)
        } catch {
            return .failure(error)
        }
    }

    /// Redeems a one-time pairing code and stores the returned token as a manual login does.
    func pair(with payload: PairingPayload) async -> Result<ConnectionConfig, Error> {
        do {
            let key = pairingKey()
            let grant = try await redeemer.redeem(payload: payload, deviceLabel: outgoingDeviceLabel,
                                                  signing: try key?.registration(pairingCode: payload.code))
            return .success(try adopt(grant, server: payload.serverURL, signer: Self.signer(key, boundBy: grant)))
        } catch {
            return .failure(error)
        }
    }

    /// A fresh Secure Enclave key for a pairing or sign-in that will bind it; nil where unavailable.
    func newSigningKey() -> PendingSecureEnclaveSigner? { pairingKey() }

    /// The key the server bound to a new token, so replies from this Mac are signed; nil when the
    /// server bound none (an older server, or no Secure Enclave).
    static func signer(_ key: PendingSecureEnclaveSigner?, boundBy grant: PairingRedemptionGrant)
        -> SecureEnclaveMessageSigner? {
        key.flatMap { key in
            grant.signingKeyID.flatMap { $0.isEmpty ? nil : key.bind(bossID: grant.bossID, keyID: $0) }
        }
    }

    /// The device label as sent to the server by pairing and by Sign in with iPhone.
    var outgoingDeviceLabel: String {
        DeviceLabel.sanitize(deviceLabel, fallback: "Mac") // i18n-exempt: fallback device name sent to the server
    }

    /// Stores a token granted by a pairing code or by Sign in with iPhone, as a manual login does.
    func adopt(
        _ grant: PairingRedemptionGrant, server: URL, signer: SecureEnclaveMessageSigner? = nil
    ) throws -> ConnectionConfig {
        let accepted = ConnectionConfig(serverURL: server, bossToken: grant.token)
        // The token and its key change together: if the token cannot be written, the previous key is
        // put back, so the Mac never pairs a new key with an old token (every reply would be refused).
        let previousSigner = try signerStore.read()
        try MacMessageSigning.replace(with: signer, in: signerStore)
        do {
            try keychain.write(accepted.bossToken)
        } catch {
            try? MacMessageSigning.replace(with: previousSigner, in: signerStore)
            throw error
        }
        defaults.set(accepted.serverURL.absoluteString, forKey: AppConstants.Storage.serverURL)
        serverAddress = accepted.serverURL.absoluteString
        bossToken = accepted.bossToken
        clientExchangeNotice = nil
        activeClientConfig = accepted
        return accepted
    }

    func sound(for priority: MessagePriority) -> OptionSound {
        prioritySounds[priority] ?? Self.defaultPrioritySounds[priority] ?? .fallback
    }

    func activateDeviceToken(
        _ token: String, replacing current: ConnectionConfig
    ) throws -> ConnectionConfig {
        guard activeClientConfig == current else { throw CancellationError() }
        let accepted = ConnectionConfig(serverURL: current.serverURL, bossToken: token)
        try MacMessageSigning.replace(with: nil, in: signerStore)
        try keychain.write(token)
        bossToken = token
        serverAddress = current.serverURL.absoluteString
        clientExchangeNotice = nil
        activeClientConfig = accepted
        return accepted
    }

    func setSound(_ sound: OptionSound, for priority: MessagePriority) {
        var next = prioritySounds
        next[priority] = sound
        prioritySounds = next
    }

    private func persistPrioritySounds() {
        let raw = prioritySounds.reduce(into: [String: String]()) { values, entry in
            values[entry.key.rawValue] = entry.value.rawValue
        }
        defaults.set(raw, forKey: Self.prioritySoundsKey)
    }

    private static func loadPrioritySounds(
        from defaults: UserDefaults
    ) -> [MessagePriority: OptionSound] {
        guard let raw = defaults.dictionary(forKey: prioritySoundsKey) as? [String: String] else {
            return defaultPrioritySounds
        }
        var sounds = defaultPrioritySounds
        for (priorityValue, soundValue) in raw {
            guard let priority = MessagePriority(rawValue: priorityValue),
                  let sound = OptionSound(rawValue: soundValue) else { continue }
            sounds[priority] = sound
        }
        return sounds
    }

    private static let defaultPrioritySounds: [MessagePriority: OptionSound] = [
        .critical: .sosumi,
        .high: .glass,
        .normal: .pop,
        .low: .none,
    ]
}
