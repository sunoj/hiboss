// Holds the boss connection: server URL in defaults, token in the Keychain.
// Exports: ConnectionStore observable used to gate onboarding and build the API.
// Dependencies: HibossKit (KeychainStore, makeConnectionConfig, HibossAPI).

import Combine
import Foundation
import WidgetKit
import HibossKit
import Security
import UIKit

protocol ConnectionPairingRedeeming: Sendable {
    func redeem(payload: PairingPayload, deviceLabel: String) async throws -> PairingRedemption
}

extension PairingRedeemer: ConnectionPairingRedeeming {}

@MainActor
final class ConnectionStore: ObservableObject {
    @Published var serverAddress: String
    @Published var bossToken: String
    @Published var deviceLabel = UIDevice.current.name
    @Published private(set) var clientExchangeNotice: String?
    @Published private(set) var config: ConnectionConfig? {
        didSet {
            if let config { AccountAuthorization.shared.connect(config) }
            else { AccountAuthorization.shared.disconnect() }
            sharedDefaults?.set(config?.serverURL.absoluteString, forKey: AppConstants.Storage.serverURL)
            if oldValue != config {
                WidgetCenter.shared.reloadTimelines(ofKind: PanelWidgetLink.kind)
                WidgetCenter.shared.reloadTimelines(ofKind: PanelWidgetLink.currentKind)
            }
        }
    }
    /// True until the first `restore()` completes, so the shell can show a neutral
    /// splash instead of flashing onboarding for an already-configured user.
    @Published private(set) var isRestoring = true

    private let defaults: UserDefaults
    private let keychain: any TokenStoring
    private let legacyKeychain: (any TokenRemoving)?
    private let sharedDefaults: UserDefaults?
    private let signerStore: any MessageSignerStoring
    private let pairingRedeemer: any ConnectionPairingRedeeming
    private let clientsAPI: (ConnectionConfig) -> any BossClientsServing
    private let onSignOut: @MainActor (HibossAPI?) -> Void
    private(set) var messageSigner: SecureEnclaveMessageSigner?
    private var authorizationObservation: AnyCancellable?
    private var protectedDataObservation: AnyCancellable?
    private var isRestoreInFlight = false

    init(
        defaults: UserDefaults = .standard,
        keychain: (any TokenStoring)? = nil,
        legacyKeychain: (any TokenRemoving)? = nil,
        sharedDefaults: UserDefaults? = UserDefaults(suiteName: ShareConnection.appGroup),
        signerStore: (any MessageSignerStoring)? = nil,
        pairingRedeemer: any ConnectionPairingRedeeming = PairingRedeemer(),
        clientsAPI: @escaping (ConnectionConfig) -> any BossClientsServing = { HibossAPI(config: $0) },
        onSignOut: @escaping @MainActor (HibossAPI?) -> Void = { PushManager.shared.signOut(api: $0) }
    ) {
        self.defaults = defaults
        self.keychain = keychain ?? KeychainStore(
            service: HiBossStore.keychainService, account: HiBossStore.keychainAccount,
            accessGroup: ShareConnection.sharedAccessGroup
        )
        self.legacyKeychain = legacyKeychain ?? (keychain == nil ? KeychainStore(
            service: HiBossStore.keychainService, account: HiBossStore.keychainAccount,
            accessGroup: Bundle.main.object(forInfoDictionaryKey: "PrivateKeychainAccessGroup")
                as? String ?? ""
        ) : nil)
        self.sharedDefaults = sharedDefaults
        self.signerStore = signerStore ?? KeychainMessageSignerStore(
            service: HiBossStore.keychainService,
            account: HiBossStore.signingKeychainAccount
        )
        self.pairingRedeemer = pairingRedeemer
        self.clientsAPI = clientsAPI
        self.onSignOut = onSignOut
        serverAddress = defaults.string(forKey: AppConstants.Storage.serverURL) ?? ""
        bossToken = ""
        // A rejected account drops its push registration like sign-out; the server delete is
        // skipped because the rejected token cannot authorize it.
        authorizationObservation = AccountAuthorization.shared.observe { [weak self] _ in
            guard let self, AccountAuthorization.shared.hasRejectedAccount, config != nil else { return }
            onSignOut(nil)
            RecordChartCache.shared.removeAll()
            config = nil
        }
        protectedDataObservation = NotificationCenter.default
            .publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isRestoring, !self.isConfigured else { return }
                    await self.restore()
                }
            }
    }

    var isConfigured: Bool { config != nil }

    private enum RestoreRead: Sendable {
        case token(String, SecureEnclaveMessageSigner?)
        case locked
        case missing
    }

    /// Loads a persisted token and, if valid, restores the active config.
    /// A demo never loads the stored account, so `makeAPI()` stays nil for its whole session.
    /// When the Keychain is transiently locked (e.g. background/lock-screen wake), keep
    /// `isRestoring == true` so the app retries on unlock instead of flashing onboarding.
    func restore() async {
        guard !isRestoreInFlight else { return }
        isRestoreInFlight = true
        defer { isRestoreInFlight = false }
        try? await DemoDelay.wait("RESTORE")
        guard !isDemoMode else {
            isRestoring = false
            StartupLog.record("connection restored")
            return
        }
        let keychain = keychain
        let legacy = legacyKeychain
        let signerStore = signerStore
        let outcome = await Task.detached(priority: .userInitiated) {
            Self.readStoredCredentials(keychain: keychain, legacy: legacy, signerStore: signerStore)
        }.value

        if case .locked = outcome, !serverAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }

        defer {
            isRestoring = false
            if config != nil || isDemoMode { StartupLog.record("connection restored") }
        }

        guard case let .token(storedToken, signer) = outcome,
              case let .success(restoredConfig) = makeConnectionConfig(
                  serverAddress: serverAddress,
                  bossToken: storedToken
              ) else {
            bossToken = ""
            messageSigner = nil
            config = nil
            return
        }

        bossToken = storedToken
        messageSigner = signer
        config = restoredConfig
    }

    private nonisolated static func readStoredCredentials(
        keychain: any TokenStoring,
        legacy: (any TokenRemoving)?,
        signerStore: any MessageSignerStoring
    ) -> RestoreRead {
        if let legacy { try? BossTokenMigration(legacy: legacy, shared: keychain).migrate() }
        var sawLocked = false
        do {
            if let token = try keychain.read(), !token.isEmpty {
                return .token(token, try? signerStore.read())
            }
        } catch let SettingsError.keychain(status) where status == errSecInteractionNotAllowed {
            sawLocked = true
        } catch {}
        if let legacy {
            do {
                if let token = try legacy.read(), !token.isEmpty {
                    return .token(token, try? signerStore.read())
                }
            } catch let SettingsError.keychain(status) where status == errSecInteractionNotAllowed {
                sawLocked = true
            } catch {}
        }
        return sawLocked ? .locked : .missing
    }

    /// Validates + persists the entered credentials and verifies them against the server.
    func connect() async -> Result<Void, Error> {
        if let insecure = ServerAddressPolicy.check(serverAddress) { return .failure(insecure) }
        switch makeConnectionConfig(serverAddress: serverAddress, bossToken: bossToken) {
        case let .failure(error):
            return .failure(error)
        case let .success(pasted):
            let candidate: ConnectionConfig
            let notice: String?
            do {
                let login = try await ManualClientLogin.exchange(
                    config: pasted, kind: .ios, label: deviceLabel, api: clientsAPI(pasted)
                )
                candidate = login.config
                notice = login.notice
            } catch {
                return .failure(error)
            }
            do {
                try persistToken(candidate.bossToken)
            } catch {
                return .failure(error)
            }
            defaults.set(candidate.serverURL.absoluteString, forKey: AppConstants.Storage.serverURL)
            bossToken = candidate.bossToken
            clientExchangeNotice = notice
            config = candidate
            return .success(())
        }
    }

    func activateDeviceToken(_ token: String, replacing current: ConnectionConfig) throws -> HibossAPI {
        guard config == current else { throw CancellationError() }
        let accepted = ConnectionConfig(serverURL: current.serverURL, bossToken: token)
        try persistToken(token)
        bossToken = token
        serverAddress = current.serverURL.absoluteString
        clientExchangeNotice = nil
        config = accepted
        return HibossAPI(config: accepted)
    }

    private func persistToken(_ token: String) throws {
        let previous = try keychain.read()
        try keychain.write(token)
        guard previous != token else { return }
        do {
            try signerStore.delete()
        } catch {
            try keychain.write(previous ?? "")
            throw error
        }
        messageSigner = nil
    }

    /// Redeems a Mac-generated pairing code and persists the resulting connection.
    func pair(payload: PairingPayload, deviceLabel: String) async -> Result<Void, Error> {
        do {
            let redemption = try await pairingRedeemer.redeem(
                payload: payload,
                deviceLabel: deviceLabel
            )
            guard case let .success(candidate) = makeConnectionConfig(
                serverAddress: payload.serverURL.absoluteString,
                bossToken: redemption.token
            ) else {
                return .failure(SettingsError.invalidServerURL)
            }
            try signerStore.write(redemption.signer)
            do {
                try keychain.write(candidate.bossToken)
            } catch {
                try? signerStore.delete()
                throw error
            }
            defaults.set(candidate.serverURL.absoluteString, forKey: AppConstants.Storage.serverURL)
            serverAddress = candidate.serverURL.absoluteString
            bossToken = candidate.bossToken
            messageSigner = redemption.signer
            config = candidate
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    func signOut() {
        onSignOut(makeAPI())
        RecordChartCache.shared.removeAll()
        try? legacyKeychain?.delete()
        try? keychain.write("")
        try? signerStore.delete()
        bossToken = ""
        clientExchangeNotice = nil
        messageSigner = nil
        config = nil
    }

    func makeAPI() -> HibossAPI? {
        guard let config else { return nil }
        return HibossAPI(config: config, messageSigner: messageSigner)
    }
}
