// Today waits only for panels that can change "Nothing needs you": those holding a questionnaire.
// Exports TodayPanelCoverageTests. Dependencies: XCTest, the HiBoss app target.

import XCTest
@testable import HiBoss

final class TodayPanelCoverageTests: XCTestCase {
    func testTheAllClearNeedsBothSourcesOfQuestionsCurrent() {
        func shows(_ inputs: Bool, _ questionnaires: Bool, panels: Bool = true) -> Bool {
            TodayPanelCoverage.showsAllClear(noDecisions: true, requiredInputsCurrent: inputs,
                                             questionnairesCurrent: questionnaires, panelsLoaded: panels,
                                             questionnairesPending: false, connectionLost: false)
        }
        XCTAssertTrue(shows(true, true))
        XCTAssertFalse(shows(false, true), "required-input stream reconnecting: a decision may be in flight")
        XCTAssertFalse(shows(true, false), "a wall change re-opened the questionnaire check")
        XCTAssertFalse(shows(true, true, panels: false), "questionnaire expiry needs the panel's server clock")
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
