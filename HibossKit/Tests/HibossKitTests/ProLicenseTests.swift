// Unit tests for Ed25519 offline license keys, Keychain caching, and server sync.
// Covers: ProLicenseKeyVerifier, ProLicenseStore, and HibossAPI+ProLicense.
// Dependencies: XCTest, CryptoKit, Foundation, and HibossKit.

import CryptoKit
import Foundation
import XCTest
@testable import HibossKit

final class ProLicenseTests: XCTestCase {
    private final class MemoryTokenStore: TokenRemoving, @unchecked Sendable {
        var value: String?
        func read() throws -> String? { value }
        func write(_ token: String) throws { value = token }
        func delete() throws { value = nil }
    }

    private actor MockProLicenseAPI: ProLicenseServing {
        var remote: ProLicenseRecord?
        var saveCount = 0

        init(remote: ProLicenseRecord? = nil) {
            self.remote = remote
        }

        func fetchProLicense() async throws -> ProLicenseRecord? {
            remote
        }

        func saveProLicense(_ record: ProLicenseRecord) async throws -> ProLicenseRecord {
            saveCount += 1
            remote = record
            return record
        }
    }

    func testSignAndVerifyRoundTripAndActivationLink() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyData = privateKey.publicKey.rawRepresentation
        let payload = ProLicenseKeyPayload(
            id: "lic_123456",
            issuedAt: "2026-12-02T09:00:00Z"
        )

        let key = try privateKey.license(for: payload)
        XCTAssertTrue(key.hasPrefix("HIBOSS-PRO-"))

        let result = ProLicenseKeyVerifier.verify(key, publicKeyData: publicKeyData)
        XCTAssertEqual(result, .success(payload))

        // Supports whitespace and hiboss://activate?key=... links.
        let link = "hiboss://activate?key=\(key)"
        XCTAssertEqual(ProLicenseKeyVerifier.verify("  \(link)\n", publicKeyData: publicKeyData), .success(payload))

        // Rejects wrong public key.
        let otherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        XCTAssertEqual(ProLicenseKeyVerifier.verify(key, publicKeyData: otherKey), .failure(.invalidSignature))

        // Rejects tampered payload.
        let tampered = key.replacingOccurrences(of: "HIBOSS-PRO-", with: "HIBOSS-PRO-X")
        let tamperedResult = ProLicenseKeyVerifier.verify(tampered, publicKeyData: publicKeyData)
        if case .success = tamperedResult {
            XCTFail("Tampered license key must fail verification")
        }
    }

    func testRejectsUnsupportedVersionAndPlan() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyData = privateKey.publicKey.rawRepresentation

        let badVersionKey = try privateKey.license(
            for: ProLicenseKeyPayload(v: 2, id: "lic_v2", issuedAt: "2026-12-02T09:00:00Z")
        )
        XCTAssertEqual(
            ProLicenseKeyVerifier.verify(badVersionKey, publicKeyData: publicKeyData),
            .failure(.unsupportedVersion)
        )

        let badPlanKey = try privateKey.license(
            for: ProLicenseKeyPayload(id: "lic_other", plan: "other_plan", issuedAt: "2026-12-02T09:00:00Z")
        )
        XCTAssertEqual(
            ProLicenseKeyVerifier.verify(badPlanKey, publicKeyData: publicKeyData),
            .failure(.unsupportedPlan)
        )
    }

    @MainActor
    func testActivateKeyPersistsLocallyAndSyncsToServer() async throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyData = privateKey.publicKey.rawRepresentation
        let key = try privateKey.license(
            for: ProLicenseKeyPayload(id: "lic_abc", issuedAt: "2026-12-02T09:00:00Z")
        )

        let storage = MemoryTokenStore()
        let api = MockProLicenseAPI()
        let store = ProLicenseStore(storage: storage, publicKeyProvider: { publicKeyData })

        XCTAssertFalse(store.isPro)

        let outcome = await store.activate(licenseKey: key, api: api)
        guard case let .success(record) = outcome else {
            return XCTFail("Expected successful activation, got \(outcome)")
        }
        XCTAssertTrue(store.isPro)
        XCTAssertEqual(record.source, .licenseKey)
        XCTAssertEqual(record.licenseId, "lic_abc")
        let savedRemote = await api.remote
        XCTAssertEqual(savedRemote, record)

        // Fresh store restores from Keychain storage.
        let reloaded = ProLicenseStore(storage: storage, publicKeyProvider: { publicKeyData })
        XCTAssertTrue(reloaded.isPro)
        XCTAssertEqual(reloaded.status.record, record)
    }

    @MainActor
    func testSyncPullsAppStoreLicenseFromServerToMacAndPushesLocalUp() async throws {
        let appStoreRecord = ProLicenseRecord(
            source: .appStore,
            purchasedAt: "2026-12-02T09:10:00Z",
            productId: ProLicenseCatalog.appStoreProductID,
            transactionId: "2000000123456789",
            licenseId: "2000000123456789"
        )

        // Mac (empty local) syncs from server that has iOS App Store purchase -> unlocks Mac!
        let macStorage = MemoryTokenStore()
        let sharedAPI = MockProLicenseAPI(remote: appStoreRecord)
        let macStore = ProLicenseStore(storage: macStorage, publicKeyProvider: { nil })
        await macStore.sync(api: sharedAPI)
        XCTAssertTrue(macStore.isPro)
        XCTAssertEqual(macStore.status.record?.source, .appStore)
        XCTAssertNotNil(macStorage.value)

        // iOS buys offline, then syncs with fresh server -> pushes purchase to server.
        let freshAPI = MockProLicenseAPI(remote: nil)
        let iosStore = ProLicenseStore(storage: MemoryTokenStore(), publicKeyProvider: { nil })
        await iosStore.recordAppStorePurchase(
            productId: ProLicenseCatalog.appStoreProductID,
            transactionId: "2000000999999999",
            purchasedAt: Date(timeIntervalSince1970: 1_796_173_800),
            api: nil
        )
        XCTAssertTrue(iosStore.isPro)
        await iosStore.sync(api: freshAPI)
        let pushed = await freshAPI.remote
        XCTAssertEqual(pushed?.transactionId, "2000000999999999")
    }

    @MainActor
    func testSyncIgnoresForgedRemoteLicenseKey() async {
        let validPubKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        let forgedRecord = ProLicenseRecord(
            source: .licenseKey,
            purchasedAt: "2026-12-02T09:10:00Z",
            licenseKey: "HIBOSS-PRO-Zm9yZ2Vk.Zm9yZ2Vk",
            licenseId: "forged"
        )
        let api = MockProLicenseAPI(remote: forgedRecord)
        let store = ProLicenseStore(storage: MemoryTokenStore(), publicKeyProvider: { validPubKey })
        await store.sync(api: api)
        XCTAssertFalse(store.isPro)
    }

    func testVerifiesLicenseKeySignedByWorkerWebCrypto() throws {
        // Test vector generated by license-worker/src/signing.ts using Web Crypto Ed25519.
        let publicKeyData = try XCTUnwrap(
            Data(base64Encoded: "S9O/IrBJrPGjZfuMsJEmq5dvgDXLQM+ZFqMc0fmcoME=")
        )
        let key = "HIBOSS-PRO-eyJpZCI6ImxpY19jcm9zc19pbnRlcm9wIiwiaXNzdWVkX2F0IjoiMjAyNi0xMi0wMlQwOTowMDowMFoiLCJwbGFuIjoicHJvX2xpZmV0aW1lIiwidiI6MX0.8-5HwrpETsUa39N-yzaqD6necW-_6WGAtwrkVLc--uucsED8IppLf4K8KpusmafZK9adFQpMSnjlaEyhFJ1ZDw"

        let verified = ProLicenseKeyVerifier.verify(key, publicKeyData: publicKeyData)
        XCTAssertEqual(
            verified,
            .success(ProLicenseKeyPayload(id: "lic_cross_interop", issuedAt: "2026-12-02T09:00:00Z"))
        )
    }
}

private extension Curve25519.Signing.PrivateKey {
    func license(for payload: ProLicenseKeyPayload) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let payloadSegment = try encoder.encode(payload).base64URLEncodedString()
        let signature = try signature(for: Data(payloadSegment.utf8))
        return "\(ProLicenseKeyVerifier.prefix)\(payloadSegment).\(signature.base64URLEncodedString())"
    }
}
