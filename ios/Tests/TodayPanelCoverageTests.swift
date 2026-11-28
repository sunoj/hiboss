// Today waits only for panels that can change "Nothing needs you": those holding a questionnaire.
// Exports TodayPanelCoverageTests. Dependencies: XCTest, the HiBoss app target.

import XCTest
@testable import HiBoss
import HibossKit

final class TodayPanelCoverageTests: XCTestCase {
    func testTheAllClearNeedsBothSourcesOfQuestionsCurrent() {
        func shows(_ inputs: Bool, _ questionnaires: Bool, panels: Bool = true) -> Bool {
            TodayPanelCoverage.showsAllClear(noDecisions: true, requiredInputsCurrent: inputs,
                                             questionnairesCurrent: questionnaires, panelsLoaded: panels,
                                             questionnairesPending: false, connected: true)
        }
        XCTAssertTrue(shows(true, true))
        XCTAssertFalse(shows(false, true), "required-input stream reconnecting: a decision may be in flight")
        XCTAssertFalse(shows(true, false), "a wall change re-opened the questionnaire check")
        XCTAssertFalse(shows(true, true, panels: false), "questionnaire expiry needs the panel's server clock")
        XCTAssertFalse(TodayPanelCoverage.showsAllClear(
            noDecisions: true, requiredInputsCurrent: true, questionnairesCurrent: true, panelsLoaded: true,
            questionnairesPending: false, connected: false), "connecting: nothing is current yet")
    }

    @MainActor
    func testReconnectSnapshotOmittingExpiredDecisionAllowsAllClear() async {
        let now = Date()
        let decision = HistoryMessage(
            id: "expired-on-reconnect", body: "Proceed?", direction: "agent_to_boss",
            status: "delivered", priority: "critical", mode: "blocking",
            metadata: MessageMetadata(options: ["Proceed"]),
            expiresAt: now.addingTimeInterval(-60).ISO8601Format(),
            createdAt: now.addingTimeInterval(-120).ISO8601Format()
        )
        let api = TextReplyAPI(messages: [decision])
        let store = InboxStore(decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        await waitUntil { store.hasLiveRequiredSnapshot }
        func allClear() -> Bool {
            TodayPanelCoverage.showsAllClear(
                noDecisions: store.todaySnapshot(now: now).decisions.isEmpty
                    && store.expiredTodayTickets(now: now).isEmpty,
                requiredInputsCurrent: store.hasLiveRequiredSnapshot, questionnairesCurrent: true,
                panelsLoaded: true, questionnairesPending: false, connected: store.connectionState == .connected)
        }
        XCTAssertEqual(store.expiredTodayTickets(now: now).map(\.id), [decision.id])
        XCTAssertFalse(allClear())

        api.messages = []
        store.retryRequiredInputConnection()
        await waitUntil { store.hasLiveRequiredSnapshot && store.requiredInputs.isEmpty }
        XCTAssertTrue(store.hasLiveRequiredSnapshot)
        XCTAssertTrue(store.expiredTodayTickets(now: now).isEmpty)
        XCTAssertTrue(allClear())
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
