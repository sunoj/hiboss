// Verifies a known discovery failure revokes retained display coverage immediately.
// Holds metadata through the production PanelsModel while questionnaires fail.
// Dependencies: XCTest and ControlledQuestionnaireAPI.

import XCTest
@testable import HibossKit

@MainActor
final class PanelsRetainedCoverageTests: XCTestCase {
    func testKnownQuestionnaireFailureRevokesDisplayWhileMetadataIsHeld() async {
        let api = ControlledQuestionnaireAPI()
        let model = PanelsModel(api: api, demoMode: false, autoload: false)
        model.clockTask?.cancel()
        await model.load()
        XCTAssertTrue(model.hasDisplayCoverage)
        await api.holdMetadata()
        await api.failQuestions()
        let reload = Task { await model.load() }
        await api.waitForMetadata()
        for _ in 0..<100 { await Task.yield() }
        XCTAssertNotNil(model.questionnaireError)
        XCTAssertTrue(model.isFetching)
        XCTAssertFalse(model.hasDisplayCoverage, "Known question failure must suppress all-clear")
        await api.releaseMetadata()
        await reload.value
        XCTAssertNotNil(model.questionnaireError)
        XCTAssertFalse(model.hasDisplayCoverage)
    }

    func testRoutineReloadKeepsTheQuestionnaireCheckButAWallChangeRevokesIt() async {
        let api = ControlledQuestionnaireAPI()
        let model = PanelsModel(api: api, demoMode: false, autoload: false)
        model.clockTask?.cancel()
        await model.load()
        XCTAssertTrue(model.hasQuestionnaireDisplayCoverage)
        await api.holdQuestions(returning: [])
        let reload = Task { await model.load() }
        await api.waitForQuestions()
        XCTAssertFalse(model.hasCompleteQuestionnaires)
        XCTAssertTrue(model.hasQuestionnaireDisplayCoverage, "a routine reload re-reads a current check")
        model.reconcileSoon()
        XCTAssertFalse(model.hasQuestionnaireDisplayCoverage, "a wall change means questions may have changed")
        await api.releaseQuestions()
        await reload.value
    }

    func testAFailedThenRetriedCheckIsNotRetainedWhilePanelsStillLoad() async {
        let api = ControlledQuestionnaireAPI()
        let model = PanelsModel(api: api, demoMode: false, autoload: false)
        model.clockTask?.cancel()
        await model.load()
        await api.holdMetadata()
        await api.failQuestions()
        let reload = Task { await model.load() }
        await api.waitForMetadata()
        for _ in 0..<100 { await Task.yield() }
        XCTAssertNotNil(model.questionnaireError)
        XCTAssertFalse(model.retainedQuestionnaireCoverage, "a failed check ends retention")
        await api.holdQuestions(returning: [])
        let retry = Task { await model.refreshPendingQuestionnaires() }
        await api.waitForQuestions()
        XCTAssertFalse(model.hasQuestionnaireDisplayCoverage, "a retry after a failure is not a current check")
        await api.releaseQuestions()
        await retry.value
        XCTAssertTrue(model.isFetching)
        XCTAssertFalse(model.retainedQuestionnaireCoverage)
        XCTAssertEqual(model.hasQuestionnaireDisplayCoverage, model.hasCompleteQuestionnaires)
        await api.releaseMetadata()
        await reload.value
    }
}
