// Verifies that loaded session facts answer only for the session they were loaded for.
// Exports SessionFactsScopeTests; a detail reused for another message must not show the
// previous session's project avatar or agent.
// Dependencies: XCTest, HibossKit SessionsServing and SessionFactsStore.

import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class SessionFactsScopeTests: XCTestCase {
    func testFactsNeverAnswerForAnotherSession() async {
        let model = SessionFactsStore()
        await model.load(id: "aich-session", api: ScopedInventoryAPI(fails: false))
        XCTAssertEqual(model.session(for: "aich-session")?.projectSlug, "aich")
        XCTAssertNil(model.session(for: nil))
        XCTAssertNil(model.session(for: "filler-session"))
    }

    func testLoadingAnotherSessionDropsThePreviousOneEvenWhenItFails() async {
        let model = SessionFactsStore()
        await model.load(id: "aich-session", api: ScopedInventoryAPI(fails: false))
        await model.load(id: "filler-session", api: ScopedInventoryAPI(fails: true))
        XCTAssertNil(model.session)
        XCTAssertNotNil(model.error)
    }
}

private struct ScopedInventoryAPI: SessionsServing {
    let fails: Bool

    var sessionInventoryKey: String { "\(Self.self)-\(fails)" }

    func sessionPage(after cursor: String?) async throws -> SessionInventoryPage {
        if fails { throw HibossAPIError.invalidResponse }
        return SessionInventoryPage(sessions: [ProjectSession(id: "aich-session", projectId: "aich", projectSlug: "aich", branch: "main")])
    }
}
