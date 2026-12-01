// Redeems a pairing code with a fresh Secure Enclave signing key bound to this iPhone.
// Exports: PairingRedeemer, PairingRedemption, and DeviceLabel.current().
// Dependencies: HibossKit PairingRedeemClient and signing contracts, UIKit device metadata.

import Foundation
import HibossKit
import os
import UIKit

struct PairingRedeemer: Sendable {
    let client: PairingRedeemClient

    init(client: PairingRedeemClient = PairingRedeemClient()) {
        self.client = client
    }

    func redeem(payload: PairingPayload, deviceLabel: String) async throws -> PairingRedemption {
        let pendingSigner = try PendingSecureEnclaveSigner.create(clientKind: .ios)
        let grant = try await client.redeem(
            payload: payload,
            deviceLabel: DeviceLabel.sanitize(deviceLabel, fallback: "iPhone"), // i18n-exempt: fallback device name sent to the server
            signing: try pendingSigner.registration(pairingCode: payload.code)
        )
        guard let signingKeyID = grant.signingKeyID, !signingKeyID.isEmpty else {
            throw PairingRedeemError.invalidResponse
        }
        return PairingRedemption(
            token: grant.token,
            signer: pendingSigner.bind(bossID: grant.bossID, keyID: signingKeyID)
        )
    }
}

struct PairingRedemption: Sendable {
    let token: String
    let signer: SecureEnclaveMessageSigner
}

extension DeviceLabel {
    @MainActor
    static func current() -> String {
        sanitize(UIDevice.current.name, fallback: "iPhone") // i18n-exempt: fallback device name sent to the server
    }
}


// A demo redemption runs through ConnectionStore with isolated credential storage.
enum DemoPairingRedemption {
    static var isEnabled: Bool {
        #if DEBUG
        isDemoMode && DemoDelay.isHeld("PAIR_REDEMPTION")
        #else
        false
        #endif
    }

    @MainActor
    static func makeConnection() -> ConnectionStore? {
        #if DEBUG
        guard isEnabled else { return nil }
        let suite = "hiboss.demo.pair-redemption"
        guard let defaults = UserDefaults(suiteName: suite) else { return nil }
        defaults.removePersistentDomain(forName: suite)
        let credentials = DemoPairingCredentialStore()
        return ConnectionStore(defaults: defaults, keychain: credentials, sharedDefaults: nil,
                               signerStore: credentials, pairingRedeemer: DemoPairingRedeemer())
        #else
        return nil
        #endif
    }
}

#if DEBUG
private struct DemoPairingRedeemer: ConnectionPairingRedeeming {
    func redeem(payload: PairingPayload, deviceLabel: String) async throws -> PairingRedemption {
        try await DemoDelay.wait("PAIR_REDEMPTION")
        let signer = try JSONDecoder().decode(SecureEnclaveMessageSigner.self, from: Data("""
            {"keyRepresentation":"","keyID":"7f3a92c10b4ed85a","bossID":"demo-boss","clientKind":"ios"}
            """.utf8))
        return PairingRedemption(token: "demo-paired-device", signer: signer)
    }
}

private final class DemoPairingCredentialStore: TokenStoring, MessageSignerStoring {
    private let token = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let signer = OSAllocatedUnfairLock<SecureEnclaveMessageSigner?>(initialState: nil)

    func read() -> String? { token.withLock { $0 } }
    func write(_ token: String) { self.token.withLock { $0 = token } }
    func read() -> SecureEnclaveMessageSigner? { signer.withLock { $0 } }
    func write(_ signer: SecureEnclaveMessageSigner) { self.signer.withLock { $0 = signer } }
    func delete() { signer.withLock { $0 = nil } }
}
#endif
