// Verifies pending questionnaire wire pagination and failure handling with local stubs.
// Exports API unit tests; all HTTP requests are intercepted by URLProtocol.
// Dependencies: XCTest, Foundation, and HibossAPI; no live server or UI execution.

import Foundation
import XCTest
@testable import HibossKit

final class QuestionnaireAPITests: XCTestCase {
    override func tearDown() { QuestionnaireURLProtocol.handler = nil; super.tearDown() }

    func testLoadsAllPagesAndEncodesTheOpaqueCursor() async throws {
        QuestionnaireURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/interaction-requests")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer unit-token")
            let cursor = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
            let id = cursor == nil ? "first" : "second"
            if let cursor { XCTAssertEqual(cursor, "opaque/+?=") }
            let next: PanelValue = cursor == nil ? .string("opaque/+?=") : .null
            let page: PanelValue = .object(["requests": .array([.object([
                "requestId": .string(id), "panelId": .string("panel"), "requestRevision": .number(2), "title": .string("Settings"),
                "blocking": .bool(false), "expiresAt": .null, "createdAt": .string("2026-09-11T00:00:00Z")])]), "nextCursor": next])
            return (200, try JSONEncoder().encode(page))
        }
        let records = try await api().fetchPendingQuestionnaires()
        XCTAssertEqual(records.map(\.id), ["first", "second"])
        XCTAssertFalse(records[0].blocking)
        XCTAssertEqual(records[0].requestRevision, 2)
    }

    func testRejectsRepeatedCursorsInsteadOfLoopingForever() async throws {
        QuestionnaireURLProtocol.handler = { _ in (200, Data(#"{"requests":[],"nextCursor":"repeated"}"#.utf8)) }
        do { _ = try await api().fetchPendingQuestionnaires(); XCTFail("Expected invalid pagination") }
        catch { XCTAssertTrue(error is HibossAPIError) }
    }

    func testDoesNotTreatAuthenticationFailureAsAnEmptyInbox() async throws {
        QuestionnaireURLProtocol.handler = { _ in (401, Data(#"{"error":"Unauthorized"}"#.utf8)) }
        do { _ = try await api().fetchPendingQuestionnaires(); XCTFail("Expected authentication failure") }
        catch { XCTAssertEqual((error as? HibossAPIError)?.isAuthFailure, true) }
    }

    @MainActor
    func testStructuredSubmissionClearsTheAccountOnlyForRejectedCredentials() async throws {
        let client = api()
        defer { AccountAuthorization.shared.connect(nil) }
        let definition = QuestionnaireDefinition(title: "Settings", kind: "intake", blocking: true,
            formSpec: PanelSpec(root: "root", elements: [:]), answerSchema: .object([:]),
            defaults: .object([:]), context: .object([:]))
        let record = QuestionnaireRecord(requestId: "request", panelId: "panel", requestRevision: 1,
            definitionRevision: 1, state: "open", expiresAt: nil, withdrawalReason: nil,
            definition: definition, submission: nil)
        for (status, rejectsAccount) in [(401, true), (403, false)] {
            AccountAuthorization.shared.connect(client.config)
            var cleared = false
            let observation = AccountAuthorization.shared.observe { _ in cleared = true }
            QuestionnaireURLProtocol.handler = { _ in
                (status, Data(#"{"error":{"message":"Rejected"}}"#.utf8))
            }
            do {
                _ = try await client.submitQuestionnaire(record, bossID: "boss", submissionID: "submission",
                                                         answers: .object([:]))
                XCTFail("Expected a rejected submission")
            } catch { XCTAssertEqual((error as? HibossAPIError)?.isAuthFailure, rejectsAccount) }
            XCTAssertEqual(cleared, rejectsAccount, "Only rejected credentials clear the account (HTTP \(status))")
            observation.cancel()
        }
    }

    func testBossIdentityReadsIdAndRoleFromTheProfile() async throws {
        QuestionnaireURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/boss/me")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer unit-token")
            return (200, Data(#"""
            {"id":"boss_7","name":"Ming","role":"manager","telegram_user_id":null,"discord_user_id":"42",
             "agent_id":null,"preferences":{"privatePush":true},"created_at":"2026-09-01 08:00:00",
             "pushMode":"relay","token_id":"tok_1","agent_ids":["agent_a","agent_b"]}
            """#.utf8))
        }
        let identity = try await api().fetchBossIdentity()
        XCTAssertEqual(identity, BossIdentity(id: "boss_7", role: "manager"))
    }

    @MainActor
    func testConfiguredPanelsSignQuestionnairesWithTheInjectedSigner() async throws {
        let config = ConnectionConfig(serverURL: URL(string: "https://unit.test")!, bossToken: "unit-token")
        let signer = StubQuestionnaireSigner()
        let model = PanelsModel(configurationProvider: { config }, messageSigner: { signer }, demoMode: false, autoload: false)
        let service = try await model.questionnaireService()
        XCTAssertEqual((service as? HibossAPI)?.messageSigner?.keyID, signer.keyID)
    }

    private func api() -> HibossAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [QuestionnaireURLProtocol.self]
        return HibossAPI(config: ConnectionConfig(serverURL: URL(string: "https://unit.test")!, bossToken: "unit-token"), session: URLSession(configuration: config))
    }
}

private struct StubQuestionnaireSigner: BossMessageSignatureProvider {
    let keyID = "paired-device-key"
    let bossID = "boss"
    func signature(for data: Data) throws -> Data { Data(repeating: 1, count: 64) }
}

private final class QuestionnaireURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
    override func startLoading() {
        complete {
            guard let handler = Self.handler else { throw HibossAPIError.invalidResponse }
            let (status, data) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
    }
}
