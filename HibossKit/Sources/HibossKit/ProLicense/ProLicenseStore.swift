// Keychain-backed HiBoss Pro license state with bidirectional HiBoss server sync.
// Exports: ProLicenseStore.
// Dependencies: Foundation, Combine, KeychainStore, ProLicenseKeyVerifier, and ProLicenseServing.

import Combine
import Foundation

@MainActor
public final class ProLicenseStore: ObservableObject {
    @Published public private(set) var status: ProLicenseStatus = .free
    @Published public private(set) var isSyncing = false
    @Published public private(set) var lastSyncError: String?

    public var isPro: Bool { status.isPro }

    private let storage: any TokenRemoving
    private let publicKeyProvider: @Sendable () -> Data?

    public init(
        storage: any TokenRemoving = KeychainStore(
            account: AppConstants.Storage.proLicenseKeychainAccount
        ),
        publicKeyProvider: @escaping @Sendable () -> Data? = {
            ProLicenseCatalog.verifyingPublicKeyData()
        }
    ) {
        self.storage = storage
        self.publicKeyProvider = publicKeyProvider
        restoreFromStorage()
    }

    /// Re-reads and validates the cached Pro record from local Keychain storage.
    public func restoreFromStorage() {
        guard let raw = try? storage.read(),
              let data = raw.data(using: .utf8),
              let record = try? JSONDecoder().decode(ProLicenseRecord.self, from: data),
              isValidRecord(record) else {
            status = .free
            return
        }
        status = .pro(record)
    }

    /// Activates an offline Ed25519-signed license key, caches it locally, and pushes it to the server.
    @discardableResult
    public func activate(
        licenseKey: String,
        api: (any ProLicenseServing)? = nil
    ) async -> Result<ProLicenseRecord, ProLicenseKeyError> {
        let normalized = ProLicenseKeyVerifier.normalize(licenseKey)
        switch ProLicenseKeyVerifier.verify(normalized, publicKeyData: publicKeyProvider()) {
        case let .failure(error):
            return .failure(error)
        case let .success(payload):
            let record = ProLicenseRecord(
                plan: payload.plan,
                source: .licenseKey,
                purchasedAt: payload.issuedAt,
                licenseKey: normalized,
                licenseId: payload.id
            )
            persist(record)
            await pushBestEffort(record, api: api)
            return .success(record)
        }
    }

    /// Records a StoreKit 2 verified App Store lifetime purchase and syncs it to the connected server.
    public func recordAppStorePurchase(
        productId: String,
        transactionId: String,
        purchasedAt: Date,
        api: (any ProLicenseServing)? = nil
    ) async {
        let record = ProLicenseRecord(
            plan: ProLicenseCatalog.planID,
            source: .appStore,
            purchasedAt: ISODate.format(purchasedAt),
            productId: productId,
            transactionId: transactionId,
            licenseId: transactionId
        )
        persist(record)
        await pushBestEffort(record, api: api)
    }

    /// Synchronizes Pro license status bidirectionally with the currently connected HiBoss server.
    public func sync(api: (any ProLicenseServing)?) async {
        guard let api else { return }
        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }

        do {
            let remote = try await api.fetchProLicense()
            if let remote, isValidRecord(remote) {
                if !status.isPro {
                    persist(remote)
                }
            } else if let local = status.record, isValidRecord(local) {
                _ = try await api.saveProLicense(local)
            }
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    /// Clears the locally cached Pro license (used for tests or local reset).
    public func clearLocal() {
        try? storage.delete()
        status = .free
    }

    private func persist(_ record: ProLicenseRecord) {
        status = .pro(record)
        if let data = try? JSONEncoder().encode(record),
           let encoded = String(data: data, encoding: .utf8) {
            try? storage.write(encoded)
        }
    }

    private func pushBestEffort(_ record: ProLicenseRecord, api: (any ProLicenseServing)?) async {
        guard let api else { return }
        do {
            _ = try await api.saveProLicense(record)
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    private func isValidRecord(_ record: ProLicenseRecord) -> Bool {
        guard record.plan == ProLicenseCatalog.planID else { return false }
        switch record.source {
        case .appStore:
            guard let tx = record.transactionId, !tx.isEmpty else { return false }
            return record.purchasedDate != nil
        case .licenseKey:
            guard let key = record.licenseKey else { return false }
            if case .success = ProLicenseKeyVerifier.verify(key, publicKeyData: publicKeyProvider()) {
                return true
            }
            return false
        }
    }
}
