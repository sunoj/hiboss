// Verifies that a newer server's panel states and placements never fail the whole wall.
// Exports PanelForwardCompatibilityTests; decodes PanelListPage JSON with unknown values.
// Dependencies: XCTest and HibossKit panel API models.

import XCTest
@testable import HibossKit

final class PanelForwardCompatibilityTests: XCTestCase {
    private func panel(id: String, state: String, placement: String = "automatic") -> String {
        """
        {"panelId":"\(id)","agentId":"a","targetBossId":"b","taskKey":"t","sessionId":"s",
         "title":"Test","catalogId":"panel","catalogVersion":1,"definitionRevision":1,"metadataVersion":1,
         "serverTime":1000,"summary":{},"createdAt":"2026-01-01T00:00:00Z",
         "preference":{"placement":"\(placement)","preferenceVersion":0},
         "lifecycle":{"taskState":"\(state)","mode":"run","expectedUpdateIntervalSeconds":15}}
        """
    }

    func testAnUnknownTaskStateLeavesOutOnlyThatPanel() throws {
        let json = #"{"panels":["# + panel(id: "known", state: "running") + ","
            + panel(id: "future", state: "hibernating") + #"],"nextCursor":"c"}"#
        let page = try JSONDecoder().decode(PanelListPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.panels.map(\.panelId), ["known"])
        XCTAssertEqual(page.nextCursor, "c")
    }

    func testAnUnknownPlacementReadsAsAutomatic() throws {
        let json = #"{"panels":["# + panel(id: "p", state: "lost", placement: "folder") + #"]}"#
        let page = try JSONDecoder().decode(PanelListPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.panels.first?.preference.placement, .automatic)
        XCTAssertEqual(page.panels.first?.lifecycle.taskState, .lost)
        XCTAssertNil(page.nextCursor)
    }
}
