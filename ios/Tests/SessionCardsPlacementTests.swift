// The iOS session-card placement: the demo session's cards (3 live in publish order, 3 earlier,
// one needing input, nothing for other sessions), their catalog shapes, where each card action
// leads, and the width and size-class rules for strip versus column.
// Exports: SessionCardsPlacementTests. Dependencies: XCTest, HibossKit, HiBoss (testable).

import HibossKit
import SwiftUI
import XCTest
@testable import HiBoss

@MainActor
final class SessionCardsPlacementTests: XCTestCase {
    private func demoPanels() async -> PanelsModel {
        let panels = PanelsModel(api: DemoSessionCardsAPI(), demoMode: false, autoload: false)
        await panels.load()
        return panels
    }

    func testDemoSessionShowsThreeLiveCardsInPublishOrderAndThreeEarlier() async {
        let panels = await demoPanels()
        let cards = SessionCardsModel(panels: panels, sessionID: DemoSessionCards.sessionID).cards
        XCTAssertEqual(cards.live.map(\.id), ["demo-cards-checklist", "demo-cards-tests", "demo-cards-monitor"])
        XCTAssertEqual(Set(cards.earlier.map(\.id)), ["demo-cards-bench", "demo-cards-smoke", "demo-cards-assets"])
        XCTAssertEqual(cards.needsYouCount, 1)
        XCTAssertEqual(cards.firstNeedingInput, 1)
    }

    func testOtherDemoSessionsHaveNoCards() async {
        let panels = await demoPanels()
        for session in ["sess-pay", "sess-data", "another-session"] {
            XCTAssertTrue(SessionCardsModel(panels: panels, sessionID: session).cards.isEmpty, session)
        }
    }

    func testDemoCardsUseTheirCatalogShapes() async {
        let panels = await demoPanels()
        let shapes = Dictionary(uniqueKeysWithValues: panels.tiles.map { ($0.id, PanelCardShape(spec: $0.fixture.spec)) })
        XCTAssertEqual(shapes["demo-cards-checklist"], .checklist)
        XCTAssertEqual(shapes["demo-cards-tests"], .testSuite)
        XCTAssertEqual(shapes["demo-cards-monitor"], .monitor)
    }

    func testDemoChecklistHasThirtyOneItems() throws {
        let items = try XCTUnwrap(DemoSessionCards.checklistTask["items"] as? [[String: String]])
        XCTAssertEqual(items.count, 31)
        XCTAssertEqual(items.filter { $0["status"] == "Done" }.count, 21)
        XCTAssertEqual(items.filter { $0["status"] == "Blocked" }.count, 3)
    }

    func testActionsOpenTheDetailAtTheirAnchorAndAcknowledgeStaysInPlace() {
        XCTAssertNil(SessionCardDestination.route(for: .acknowledge, card: "c"))
        XCTAssertEqual(SessionCardDestination.route(for: .answer, card: "c")?.anchor, .questions)
        XCTAssertEqual(SessionCardDestination.route(for: .openDone, card: "c")?.anchor, .content)
        XCTAssertEqual(SessionCardDestination.route(for: .showBlocked, card: "c")?.anchor, .content)
        XCTAssertNil(SessionCardDestination.route(for: .open, card: "c")?.anchor)
        XCTAssertNotEqual(SessionCardDestination(cardID: "c", action: .open).id,
                          SessionCardDestination(cardID: "c", action: .answer).id)
    }

    func testColumnFromEightHundredTwentyPointsAndPagesBySizeClass() {
        XCTAssertFalse(SessionCardsSizing.showsColumn(width: 819))
        XCTAssertTrue(SessionCardsSizing.showsColumn(width: 820))
        XCTAssertEqual(SessionCardsSizing.cardsPerPage(.compact), 1)
        XCTAssertEqual(SessionCardsSizing.cardsPerPage(.regular), 2)
        XCTAssertTrue(SessionCardsSizing.pushesDetail(.compact))
        XCTAssertFalse(SessionCardsSizing.pushesDetail(.regular))
    }

    func testMarkingAFinishedCardSeenIsRecordedByTheDemoService() async throws {
        let api = DemoSessionCardsAPI()
        let preference = try await api.updatePanelPreference("demo-cards-bench", command: PanelPreferenceCommand(
            expectedPreferenceVersion: 1, seenTerminalVersion: 1))
        XCTAssertEqual(preference.seenTerminalVersion, 1)
        XCTAssertEqual(preference.preferenceVersion, 2)
    }
}
