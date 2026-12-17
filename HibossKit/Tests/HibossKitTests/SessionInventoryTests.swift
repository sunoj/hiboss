// Covers the incremental session inventory: deltas, removals, fallbacks, indexes and the API cursor.
// Also checks that HibossAPI sends the server cursor back as updated_after.
// Dependencies: XCTest, HibossKit and the in-memory HTTPTestProtocol transport.

import XCTest
@testable import HibossKit

@MainActor
final class SessionInventoryTests: XCTestCase {
    private final class Server: SessionsServing, @unchecked Sendable {
        var pages: [SessionInventoryPage] = []
        var failure: HibossAPIError?
        var gate: (@Sendable () async -> Void)?
        private(set) var cursors: [String?] = []
        var sessionInventoryKey: String { "test" }
        func sessionPage(after cursor: String?) async throws -> SessionInventoryPage {
            cursors.append(cursor)
            await gate?()
            if cursor != nil, let failure { throw failure }
            return pages.removeFirst()
        }
    }

    private func session(_ id: String, seen: String, status: String = "working",
                         project: String? = nil, slug: String? = nil) -> ProjectSession {
        ProjectSession(id: id, projectId: project, projectSlug: slug, branch: nil, status: status, lastSeenAt: seen)
    }

    func testMergesDeltasAndRemovalsAfterOneFullRead() async throws {
        let inventory = SessionInventory(), server = Server()
        server.pages = [
            SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:00:00"),
                                            session("b", seen: "2026-11-22 09:00:00")], cursor: "c0"),
            SessionInventoryPage(sessions: [session("b", seen: "2026-11-22 10:05:00", status: "idle"),
                                            session("c", seen: "2026-11-22 10:01:00")],
                                 removed: ["a"], cursor: "c1"),
        ]
        try await inventory.refresh(using: server)
        XCTAssertEqual(inventory.sessions.map(\.id), ["a", "b"])
        try await inventory.refresh(using: server)
        XCTAssertEqual(inventory.sessions.map(\.id), ["b", "c"])
        XCTAssertEqual(inventory.session(id: "b")?.status, "idle")
        XCTAssertNil(inventory.session(id: "a"))
        XCTAssertNil(inventory.lastSeen(id: "a"))
        XCTAssertNotNil(inventory.lastSeen(id: "c"))
        XCTAssertEqual(server.cursors, [nil, "c0"])
    }

    func testOnlyARefusedCursorFallsBackToAFullRead() async throws {
        let inventory = SessionInventory(), server = Server()
        let page = SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:00:00")], cursor: "c1")
        server.pages = [page, page]
        try await inventory.refresh(using: server)
        server.failure = .requestFailed(status: 503, message: "")
        do { try await inventory.refresh(using: server); XCTFail("expected the outage to surface") } catch {}
        XCTAssertEqual(inventory.count, 1)
        for status in [409, 400] {
            server.failure = .requestFailed(status: status, message: "")
            server.pages = [SessionInventoryPage(sessions: [session("z", seen: "2026-11-22 11:00:00")], cursor: "c2")]
            try await inventory.refresh(using: server)
            XCTAssertEqual(inventory.sessions.map(\.id), ["z"])
        }
        XCTAssertEqual(server.cursors, [nil, "c1", "c1", nil, "c2", nil])
    }

    func testAnEmptyDeltaPublishesNoChange() async throws {
        let inventory = SessionInventory(), server = Server()
        let row = session("a", seen: "2026-11-22 10:00:00")
        server.pages = [SessionInventoryPage(sessions: [row], cursor: "c0"),
                        SessionInventoryPage(sessions: [], removed: [], cursor: "c1"),
                        SessionInventoryPage(sessions: [row], removed: ["gone"], cursor: "c2")]
        try await inventory.refresh(using: server)
        let revision = inventory.revision
        try await inventory.refresh(using: server)
        try await inventory.refresh(using: server)
        XCTAssertEqual(inventory.revision, revision)
        XCTAssertEqual(server.cursors, [nil, "c0", "c1"])
    }

    func testServerWithoutCursorIsAlwaysReadInFull() async throws {
        let inventory = SessionInventory(), server = Server()
        server.pages = [SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:00:00")]),
                        SessionInventoryPage(sessions: [session("b", seen: "2026-11-22 10:00:00")])]
        try await inventory.refresh(using: server)
        try await inventory.refresh(using: server)
        XCTAssertEqual(inventory.sessions.map(\.id), ["b"])
        XCTAssertEqual(server.cursors, [nil, nil])
    }

    func testConcurrentRefreshesShareOneRequest() async throws {
        let inventory = SessionInventory(), server = Server()
        server.pages = [SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:00:00")], cursor: "c0")]
        server.gate = { await Task.yield() }
        async let first: Void = inventory.refresh(using: server)
        async let second: Void = inventory.refresh(using: server)
        _ = try await (first, second)
        XCTAssertEqual(server.cursors, [nil])
    }

    func testResetDiscardsAReadThatWasInFlight() async throws {
        let inventory = SessionInventory(), server = Server()
        server.pages = [SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:00:00")], cursor: "c0")]
        server.gate = { await MainActor.run { inventory.reset() } }
        try? await inventory.refresh(using: server)
        XCTAssertEqual(inventory.count, 0)
    }

    func testProjectIndexesFollowMovesAndRemovals() async throws {
        let inventory = SessionInventory(sessions: [
            session("a", seen: "2026-11-22 10:00:00", project: "p1", slug: "repo"),
            session("b", seen: "2026-11-22 10:01:00", slug: "repo"),
            session("c", seen: "2026-11-22 10:02:00", project: "p2", slug: "repo"),
        ])
        XCTAssertEqual(Set(inventory.members(projectID: "p1", slug: "repo").map(\.id)), ["a", "b"])
        XCTAssertEqual(Set(inventory.members(projectID: nil, slug: "repo").map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(inventory.sessions(named: ["REPO"]).map(\.id), ["c", "b", "a"])
        inventory.apply(SessionInventoryPage(sessions: [session("a", seen: "2026-11-22 10:03:00", project: "p2",
                                                                slug: "other")], removed: ["b"]), replacing: false)
        XCTAssertEqual(inventory.members(projectID: "p1", slug: "repo").map(\.id), [])
        XCTAssertEqual(Set(inventory.members(projectID: "p2", slug: nil).map(\.id)), ["a", "c"])
        XCTAssertEqual(inventory.sessions(named: ["repo"]).map(\.id), ["c"])
        XCTAssertEqual(inventory.sessions(named: ["other"]).map(\.id), ["a"])
    }

    func testAccountsDoNotShareAnInventory() {
        let url = URL(string: "https://hiboss.example")!
        let one = SessionInventory.key(for: ConnectionConfig(serverURL: url, bossToken: "one"))
        let two = SessionInventory.key(for: ConnectionConfig(serverURL: url, bossToken: "two"))
        XCTAssertNotEqual(one, two)
        XCTAssertFalse(one.contains("one"))
        XCTAssertFalse(SessionInventory.shared(for: one) === SessionInventory.shared(for: two))
        XCTAssertTrue(SessionInventory.shared(for: one) === SessionInventory.shared(for: one))
    }

    func testAPISendsTheCursorBackAsUpdatedAfter() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [InventoryURLProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let api = HibossAPI(config: ConnectionConfig(
            serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")), bossToken: "inventory-\(UUID())"),
            session: session)
        let first = try await api.sessionInventory().sessions
        let second = try await api.sessionInventory().sessions
        XCTAssertEqual(first.map(\.id), ["s1"])
        XCTAssertEqual(second.map(\.id), ["s2"])
        XCTAssertEqual(InventoryURLProtocol.queries, [
            "include_inactive=true", "include_inactive=true&updated_after=2026-11-22%2010:00:00",
        ])
    }
}

private final class InventoryURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var queries: [String] = []

    override func startLoading() {
        XCTAssertEqual(request.url?.path, "/api/boss/sessions")
        let query = request.url?.query ?? ""
        Self.queries.append(query)
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let payload = query.contains("updated_after")
            ? #"{"sessions":[{"id":"s2","last_seen_at":"2026-11-22 10:01:00"}],"removed":["s1"],"cursor":"2026-11-22 10:01:00"}"#
            : #"{"sessions":[{"id":"s1","last_seen_at":"2026-11-22 10:00:00"}],"cursor":"2026-11-22 10:00:00"}"#
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
