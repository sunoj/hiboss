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

    @MainActor
    func testDroppedCriticalDecisionAllowsAllClearWithOrWithoutTypedTimeout() {
        let afterDeadline = Date()
        let decision = HistoryMessage(
            id: "dropped-critical", body: "Proceed?", direction: "agent_to_boss",
            status: "delivered", priority: "critical", mode: "blocking",
            metadata: MessageMetadata(options: ["Proceed"]),
            expiresAt: afterDeadline.addingTimeInterval(-60).ISO8601Format(),
            createdAt: afterDeadline.addingTimeInterval(-120).ISO8601Format()
        )

        for receivesTimeout in [false, true] {
            let store = InboxStore(decisionAlertsEnabled: false)
            store.connectionState = .connected
            store.requiredInputLoaded = true
            store.requiredInputReady = true
            store.history = [decision]
            store.requiredInputs = [decision]
            XCTAssertEqual(store.expiredTodayTickets(now: afterDeadline).map(\.id), [decision.id])

            store.applyResolution(decision.id)
            if receivesTimeout {
                store.handle(.resolved(.init(id: decision.id, status: .expired)))
                XCTAssertTrue(store.withdrawn.contains(decision.id))
            }

            let today = store.todaySnapshot(now: afterDeadline)
            let expired = store.expiredTodayTickets(now: afterDeadline)
            XCTAssertTrue(today.decisions.isEmpty)
            XCTAssertTrue(expired.isEmpty)
            XCTAssertTrue(TodayPanelCoverage.showsAllClear(
                noDecisions: today.decisions.isEmpty && expired.isEmpty,
                requiredInputsCurrent: store.hasLiveRequiredSnapshot, questionnairesCurrent: true,
                panelsLoaded: true, questionnairesPending: false, connected: store.connectionState == .connected
            ), "Typed timeout received: \(receivesTimeout)")
            XCTAssertEqual(store.history.map(\.id), [decision.id])
        }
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

    func testCurrentQuestionnairesStillBlockAllClearWhenAnAnswerIsPending() {
        XCTAssertFalse(TodayPanelCoverage.showsAllClear(
            noDecisions: true, requiredInputsCurrent: true, questionnairesCurrent: true,
            panelsLoaded: true, questionnairesPending: true, connected: true))
    }

    func testCurrentEmptyQuestionnairesDoNotHideAnOpenDecision() {
        XCTAssertFalse(TodayPanelCoverage.showsAllClear(
            noDecisions: false, requiredInputsCurrent: true, questionnairesCurrent: true,
            panelsLoaded: true, questionnairesPending: false, connected: true))
    }
}
