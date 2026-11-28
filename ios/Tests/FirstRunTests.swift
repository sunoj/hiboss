// First-run coverage: the HTTPS rule, tapped pairing links and the demo residue purge.
// Exports: FirstRunTests.
// Dependencies: XCTest, HibossKit storage contracts, and the HiBoss app target.

import Combine
import Foundation
import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class FirstRunTests: XCTestCase {
    func testPlainHTTPServerIsRefusedWithTheHTTPSMessageBeforeAnyRequest() async throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let tokens = MigrationTokenStore(nil)
        let store = ConnectionStore(defaults: defaults, keychain: tokens, sharedDefaults: nil,
                                    signerStore: FirstRunSignerStore(), clientsAPI: { _ in
            XCTFail("An http:// server must be refused before any request")
            return HibossAPI(config: ConnectionConfig(serverURL: URL(fileURLWithPath: "/"), bossToken: "x"))
        })
        store.serverAddress = "http://hiboss.example.com"
        store.bossToken = "hb_token"

        guard case let .failure(error) = await store.connect() else { return XCTFail("expected failure") }
        XCTAssertEqual(error as? ServerAddressError, .requiresHTTPS)
        XCTAssertTrue(error.localizedDescription.contains("HTTPS"))
        XCTAssertEqual(tokens.writes, 0)
    }

    func testCancelledPairingVerifiesTheManualTokenOnlyAtItsOriginalServer() async throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            AccountAuthorization.shared.connect(nil)
        }
        let requests = VerificationRequests()
        let store = ConnectionStore(
            defaults: defaults, keychain: MigrationTokenStore(nil), sharedDefaults: nil,
            signerStore: FirstRunSignerStore(), pairingRedeemer: UnexpectedPairingRedemption(),
            clientsAPI: { VerificationAPI(config: $0, requests: requests) }
        )
        let onboarding = ConnectOnboardingState()
        let manualServer = try XCTUnwrap(URL(string: "https://a.example"))
        let payload = try pairingPayloadForServerB()

        onboarding.showBossToken()
        store.serverAddress = manualServer.absoluteString
        store.bossToken = "manual-fixture"
        onboarding.hideBossToken()
        onboarding.pair(payload, using: store)
        XCTAssertEqual(onboarding.pairingPayload, payload)
        XCTAssertTrue(onboarding.cancelPairing())
        XCTAssertNil(onboarding.pairingPayload)
        onboarding.showBossToken()
        XCTAssertTrue(onboarding.showsBossToken)

        let tokenWasCleared = store.bossToken.isEmpty
        let result = await store.connect()
        let verificationURLs = await requests.urls
        XCTAssertEqual(verificationURLs, tokenWasCleared ? [] : [manualServer])
        if !tokenWasCleared { try result.get() }
    }

    func testRedemptionResponseAfterPairingProgressPersistsTheCredential() async throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            AccountAuthorization.shared.connect(nil)
        }
        let tokens = MigrationTokenStore(nil)
        let admitted = expectation(description: "redemption admitted")
        let redemption = HeldPairingRedemption(admitted: admitted)
        let store = ConnectionStore(defaults: defaults, keychain: tokens, sharedDefaults: nil,
                                    signerStore: FirstRunSignerStore(), pairingRedeemer: redemption)
        let onboarding = ConnectOnboardingState()
        let payload = try pairingPayloadForServerB()
        let paired = expectation(description: "pairing completed")
        let observation = onboarding.$paired.dropFirst().sink { if $0 { paired.fulfill() } }
        defer { observation.cancel() }

        onboarding.pair(payload, using: store)
        await fulfillment(of: [admitted], timeout: 5)
        XCTAssertEqual(onboarding.pairingPayload, payload)
        XCTAssertTrue(onboarding.connecting)
        XCTAssertFalse(onboarding.paired)
        XCTAssertFalse(onboarding.canCancelPairing)
        XCTAssertNil(tokens.value)

        await redemption.release()
        await fulfillment(of: [paired], timeout: 5)
        let restored = ConnectionStore(defaults: defaults, keychain: tokens, sharedDefaults: nil,
                                       signerStore: FirstRunSignerStore())
        await restored.restore()
        XCTAssertEqual(restored.config?.serverURL, payload.serverURL)
        XCTAssertEqual(restored.config?.bossToken, "paired-fixture")
    }

    private func pairingPayloadForServerB() throws -> PairingPayload {
        try PairingPayload.make(server: "https://b.example",
                                code: "hb_pair_" + String(repeating: "a", count: 64)).get()
    }

    func testAdmittedPairingPersistsTheCredentialEvenIfItsCallerIsCancelled() async throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            AccountAuthorization.shared.connect(nil)
        }
        let tokens = MigrationTokenStore(nil)
        let admitted = expectation(description: "redemption admitted")
        let redeemer = HeldPairingRedemption(admitted: admitted)
        let store = ConnectionStore(defaults: defaults, keychain: tokens, sharedDefaults: nil,
                                    signerStore: FirstRunSignerStore(), pairingRedeemer: redeemer)
        let payload = try PairingPayload.make(server: "https://b.example",
                                              code: "hb_pair_" + String(repeating: "a", count: 64)).get()
        store.serverAddress = "https://a.example"
        store.bossToken = "manual-fixture"
        let pairing = Task { await store.pair(payload: payload, deviceLabel: "Test iPhone") }
        await fulfillment(of: [admitted], timeout: 5)
        XCTAssertEqual(store.serverAddress, "https://a.example")
        XCTAssertEqual(store.bossToken, "manual-fixture")
        XCTAssertNil(tokens.value)
        pairing.cancel()
        await redeemer.release()
        try await pairing.value.get()
        XCTAssertEqual(tokens.value, "paired-fixture")
        XCTAssertEqual(store.config?.bossToken, tokens.value)
        XCTAssertEqual(store.messageSigner?.keyID, "fixture")
        XCTAssertEqual(store.serverAddress, "https://b.example")
        XCTAssertEqual(defaults.string(forKey: AppConstants.Storage.serverURL), store.serverAddress)
    }

    func testHTTPSAndLoopbackAddressesPassTheRule() {
        XCTAssertNil(ServerAddressPolicy.check("https://hiboss.example.com"))
        XCTAssertNil(ServerAddressPolicy.check("hiboss.example.com"))
        XCTAssertNil(ServerAddressPolicy.check("http://localhost:8787"))
        XCTAssertEqual(ServerAddressPolicy.check(" HTTP://10.0.0.2 "), .requiresHTTPS)
        XCTAssertEqual(ServerAddressPolicy.message(for: .insecureServer),
                       ServerAddressError.requiresHTTPS.localizedDescription)
        let ats = URLError(.appTransportSecurityRequiresSecureConnection)
        XCTAssertEqual(ServerAddressPolicy.describe(ats), ServerAddressError.requiresHTTPS.localizedDescription)
    }

    func testTappedPairLinkIsHeldOnceAndOtherLinksAreIgnored() throws {
        let inbox = PairingLinkInbox()
        let code = "hb_pair_" + String(repeating: "a", count: 64)
        inbox.receive(try XCTUnwrap(URL(string: "hiboss://")))
        inbox.receive(try XCTUnwrap(URL(string: "hiboss://signin?server=https%3A%2F%2Fa.example&request=x")))
        XCTAssertNil(inbox.pending)

        inbox.receive(try XCTUnwrap(URL(string: "hiboss://pair?server=https%3A%2F%2Fa.example&code=\(code)")))
        XCTAssertEqual(inbox.pending?.serverURL.absoluteString, "https://a.example")
        XCTAssertEqual(inbox.take()?.code, code)
        XCTAssertNil(inbox.take(), "A link opens the redeem sheet once")
    }

    func testPlainHTTPPairingCodeFromALinkOrTheScannerGetsTheHTTPSMessage() throws {
        let raw = "hiboss://pair?server=http%3A%2F%2Fa.example&code=hb_pair_" + String(repeating: "a", count: 64)
        let https = ServerAddressError.requiresHTTPS.localizedDescription
        let inbox = PairingLinkInbox()
        inbox.receive(try XCTUnwrap(URL(string: raw)))
        XCTAssertNil(inbox.pending)
        XCTAssertEqual(inbox.takeRefusal(), https)
        XCTAssertNil(inbox.takeRefusal(), "A refusal is shown once")

        let scanner = PairingScannerView { _ in XCTFail("An http:// pairing code must not be accepted") }
        XCTAssertEqual(scanner.recognize(raw), .rejected(https))
    }

    func testDemoPurgeRemovesReadStateAndDemoDraftsOnly() throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let readsSuite = suite + ".reads"
        let standard = try XCTUnwrap(UserDefaults(suiteName: suite))
        let reads = try XCTUnwrap(UserDefaults(suiteName: readsSuite))
        addTeardownBlock {
            standard.removePersistentDomain(forName: suite)
            reads.removePersistentDomain(forName: readsSuite)
        }
        reads.set(Data("read".utf8), forKey: "session-reads")
        standard.set(Data("draft".utf8), forKey: "hiboss.questionnaire.native-demo-1234.demo-boss.intake.1")
        standard.set(Data("draft".utf8), forKey: "hiboss.questionnaire.home-demo.demo-boss.intake.1")
        standard.set(Data("real".utf8), forKey: "hiboss.questionnaire.https://a.example.boss.intake.1")

        DemoSession.purgeStoredResidue(standard: standard, readsSuite: readsSuite)

        XCTAssertNil(UserDefaults(suiteName: readsSuite)?.data(forKey: "session-reads"))
        XCTAssertNil(standard.data(forKey: "hiboss.questionnaire.native-demo-1234.demo-boss.intake.1"))
        XCTAssertNil(standard.data(forKey: "hiboss.questionnaire.home-demo.demo-boss.intake.1"))
        XCTAssertNotNil(standard.data(forKey: "hiboss.questionnaire.https://a.example.boss.intake.1"),
                        "A real account's draft is not demo residue")
    }

    func testDemoEnteredAfterAccountRejectionNeverLoadsTheStoredAccount() async throws {
        let suite = "FirstRunTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set("https://hiboss.example.com", forKey: AppConstants.Storage.serverURL)
        let tokens = MigrationTokenStore("hb_retained_token")
        DemoSession.shared.enter()
        addTeardownBlock { await DemoSession.shared.exit() }

        let store = ConnectionStore(defaults: defaults, keychain: tokens, sharedDefaults: nil,
                                    signerStore: FirstRunSignerStore(), clientsAPI: { _ in
            XCTFail("A demo must not build a real API")
            return HibossAPI(config: ConnectionConfig(serverURL: URL(fileURLWithPath: "/"), bossToken: "x"))
        })
        await store.restore()

        XCTAssertFalse(store.isConfigured, "A demo session must not hold a real account config")
        XCTAssertNil(store.makeAPI())
        XCTAssertFalse(store.isRestoring)
        XCTAssertEqual(tokens.reads, 0, "A demo must not read the stored token")
        XCTAssertNil(HiBossStore.bossAPI(), "Push and reply paths must not rebuild the real API in a demo")
    }

    func testDemoProgressMediaAreBundledFiles() {
        let urls = DemoProgressFixtures.posts.flatMap(\.media).flatMap { [$0.url, $0.posterUrl] }
            .compactMap { $0 }
        XCTAssertFalse(urls.isEmpty)
        for url in urls {
            XCTAssertTrue(url.hasPrefix("file://"), "Demo media must not reach the network: \(url)")
        }
    }
}

private struct FirstRunSignerStore: MessageSignerStoring {
    func read() throws -> SecureEnclaveMessageSigner? { nil }
    func write(_ signer: SecureEnclaveMessageSigner) throws {}
    func delete() throws {}
}

// Simulates a response already accepted by the server when the caller cancels.
private actor HeldPairingRedemption: ConnectionPairingRedeeming {
    let admitted: XCTestExpectation
    private var response: CheckedContinuation<Void, Never>?

    init(admitted: XCTestExpectation) { self.admitted = admitted }

    func redeem(payload: PairingPayload, deviceLabel: String) async throws -> PairingRedemption {
        await withCheckedContinuation {
            response = $0
            admitted.fulfill()
        }
        let signer = try JSONDecoder().decode(SecureEnclaveMessageSigner.self, from: Data("""
            {"keyRepresentation":"","keyID":"fixture","bossID":"fixture","clientKind":"ios"}
            """.utf8))
        return PairingRedemption(token: "paired-fixture", signer: signer)
    }

    func release() {
        response?.resume()
        response = nil
    }
}

private struct UnexpectedPairingRedemption: ConnectionPairingRedeeming {
    func redeem(payload: PairingPayload, deviceLabel: String) async throws -> PairingRedemption {
        XCTFail("Cancelling before redemption must never submit the code")
        throw CancellationError()
    }
}

private actor VerificationRequests {
    private(set) var urls: [URL] = []

    func record(_ url: URL) {
        urls.append(url)
    }
}

private struct VerificationAPI: BossClientsServing {
    let config: ConnectionConfig
    let requests: VerificationRequests

    func verifyConnection() async throws {
        await requests.record(config.serverURL)
    }

    func createClient(kind: BossClientKind, label: String) async throws -> BossClientGrant {
        throw URLError(.unsupportedURL)
    }

    func listClients() async throws -> [BossClient] {
        XCTFail("Manual verification should not list devices")
        return []
    }

    func revokeClient(id: BossClientID) async throws {
        XCTFail("Manual verification should not revoke a device")
    }
}
