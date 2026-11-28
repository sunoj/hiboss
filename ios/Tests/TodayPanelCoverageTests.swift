// Today waits only for panels that can change "Nothing needs you": those holding a questionnaire.
// Exports TodayPanelCoverageTests. Dependencies: XCTest, the HiBoss app target.

import XCTest
@testable import HiBoss

final class TodayPanelCoverageTests: XCTestCase {
    func testAnInvalidatedQuestionnaireCheckWithdrawsTheAllClear() {
        // Settled once, nothing ranked, but a wall change re-opened the questionnaire check.
        XCTAssertFalse(TodayPanelCoverage.showsAllClear(settledNow: false, settledBefore: true, noDecisions: true,
                                                        questionnairesChecked: false, questionnairesPending: false,
                                                        connectionLost: false))
        XCTAssertTrue(TodayPanelCoverage.showsAllClear(settledNow: false, settledBefore: true, noDecisions: true,
                                                       questionnairesChecked: true, questionnairesPending: false,
                                                       connectionLost: false))
    }

    func testAnUncoveredPanelWithAPendingQuestionnaireStillBlocksTheAllClear() {
        XCTAssertTrue(TodayPanelCoverage.isPending(panelIDs: ["a", "b"], questionnairePanelIDs: ["b"],
                                                   covered: { $0 == "a" }))
    }

    func testUncoveredPanelsWithoutQuestionnairesDoNotHoldTheAllClear() {
        XCTAssertFalse(TodayPanelCoverage.isPending(panelIDs: ["a", "b", "c"], questionnairePanelIDs: ["b"],
                                                    covered: { $0 == "b" }))
        XCTAssertFalse(TodayPanelCoverage.isPending(panelIDs: ["a"], questionnairePanelIDs: [],
                                                    covered: { _ in false }))
    }
}
