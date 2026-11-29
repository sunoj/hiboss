// UI coverage for session bubbles, collapsed step runs, and decisions answered in the transcript.
// Exports: SessionBubblesUITests.
// Dependencies: XCTest, DemoLaunchSupport.

import XCTest

final class SessionBubblesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1"])
        app.launchConfiguredDemo()
    }

    func testSessionDetailShowsBubblesAndSystemLines() {
        XCTAssertTrue(
            app.buttons["session-title"].appears(timeout: 10),
            "demo session route should open the prod-release transcript"
        )
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertTrue(
            app.descendants(matching: .any)["session-bubble-incoming"].appears(timeout: 8),
            "agent messages must render as incoming bubbles"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["session-bubble-outgoing"].exists,
            "boss messages must render as outgoing bubbles"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["session-system-line"].exists,
            "tool calls, results and hooks stay collapsed until the boss asks"
        )
        XCTAssertFalse(app.staticTexts["future_kind · kept by fallback"].exists, "unknown kinds are never shown raw")
        let steps = app.buttons["session-steps"].firstMatch
        for _ in 0..<8 where !steps.isHittable { app.swipeUp() }
        XCTAssertTrue(steps.appears(timeout: 5), "activity collapses into one steps row")
        XCTAssertTrue(steps.label.contains("3 steps"), "known activity is counted, got \(steps.label)")
        steps.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["session-system-line"].appears(timeout: 5),
            "expanding the run shows each step's detail"
        )
        XCTAssertTrue(app.buttons["system-line-expand"].exists, "long tool output must offer expand")
    }

    func testPendingDecisionIsAnsweredInPlace() {
        app.expandPinnedDecision("c1")
        let card = app.descendants(matching: .any)["transcript-decision-c1"]
        for _ in 0..<4 where !card.exists { app.swipeUp() }
        XCTAssertTrue(card.appears(timeout: 10), "the pending migration decision renders as a decision card")
        XCTAssertTrue(app.descendants(matching: .any)["decision-timing-c1"].exists,
                      "timeout consequence is shown under the choices")
        let approve = card.buttons["Approve"]
        XCTAssertTrue(approve.appears(timeout: 5), "options are answerable from the transcript")
        app.revealSessionControl(approve)
        approve.tap()
        let answer = app.descendants(matching: .any)["transcript-answer-c1"]
        for _ in 0..<4 where !answer.isHittable { app.swipeUp() }
        XCTAssertTrue(
            app.descendants(matching: .any)["transcript-answer-c1"].appears(timeout: 8),
            "the answered decision shows its answer in place"
        )
        XCTAssertFalse(card.buttons["Approve"].exists, "options leave once answered")
        let earlierAnswer = app.descendants(matching: .any)["transcript-answer-c0"]
        for _ in 0..<8 where !earlierAnswer.exists || !earlierAnswer.isHittable { app.swipeUp() }
        XCTAssertTrue(earlierAnswer.exists, "an earlier decision shows the recorded answer")
        XCTAssertTrue(earlierAnswer.isHittable, "the earlier answer remains reachable in the transcript")
    }

    @MainActor func testPendingDecisionUsesOneCardWithOptionsBeforeDefaultAndOnlyTheSessionComposer() {
        app.expandPinnedDecision("c1")
        let card = app.descendants(matching: .any)["transcript-decision-c1"]
        for _ in 0..<4 where !card.exists { app.swipeUp() }
        XCTAssertTrue(card.appears(timeout: 10))
        for _ in 0..<4 where !card.buttons["Approve"].isHittable { app.swipeUp() }
        XCTAssertEqual(card.textFields.count, 0, "the bottom session composer owns text replies")
        XCTAssertEqual(card.textViews.count, 0)
        let question = card.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Run migration?'"))
        XCTAssertEqual(question.count, 1, "the card contains the question once")
        let changes = app.staticTexts["The migration cannot be undone once it starts."]
        let approve = card.buttons["Approve"]
        let timing = card.descendants(matching: .any)["decision-timing-c1"]
        XCTAssertFalse(changes.exists)
        XCTAssertLessThan(question.firstMatch.frame.maxY, approve.frame.minY)
        XCTAssertLessThanOrEqual(approve.frame.maxY, timing.frame.minY)
        let details = card.buttons["Details"]
        app.revealSessionControl(details)
        details.tap()
        XCTAssertTrue(changes.appears(timeout: 5))
        captureDemoScreenshot(app, name: "session-expanded-evidence", test: self)
        let hide = card.buttons["Hide details"]
        app.revealSessionControl(hide)
        hide.tap()
        XCTAssertFalse(changes.exists)
        XCTAssertEqual(card.descendants(matching: .any)
            .matching(identifier: "session-bubble-incoming").count, 0)
        XCTAssertTrue(app.textFields["session-reply-draft"].isHittable)
    }
    func testLightReplyTargets() { captureReplyTargets("Light") }
    func testDarkReplyTargets() { captureReplyTargets("Dark") }

    private func captureReplyTargets(_ appearance: String) {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        let label = app.textFields["session-reply-draft"]
        XCTAssertTrue(label.appears(timeout: 10))
        XCTAssertEqual(label.label, "Reply: Which release banner grid should ship — "
                       + "coarse blocks or a fine weave?")
        keepReplyScreenshot("en-\(appearance.lowercased())-custom-answer")
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_EMPTY": "1"])
        app.launchConfiguredDemo()
        let mode = app.buttons["session-composer-mode"]
        XCTAssertTrue(mode.appears(timeout: 10))
        XCTAssertTrue(app.textFields["session-note-body"].exists)
        mode.tap()
        app.buttons["Replying to: Deployment to staging complete. All 214 tests green."].tap()
        XCTAssertTrue(label.appears(timeout: 10))
        XCTAssertEqual(label.label, "Reply: Deployment to staging complete. All 214 tests green.")
        keepReplyScreenshot("en-\(appearance.lowercased())-ordinary-reply")
    }

    func testResolvedThreadCardHasNoDefaultLine() {
        app.expandPinnedDecision("c1")
        let card = app.descendants(matching: .any)["transcript-decision-c1"]
        for _ in 0..<4 where !card.exists { app.swipeUp() }
        XCTAssertTrue(card.appears(timeout: 10))
        app.revealSessionControl(card.buttons["Approve"])
        card.buttons["Approve"].tap()
        let answer = app.descendants(matching: .any)["transcript-answer-c1"]
        for _ in 0..<4 where !answer.isHittable { app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["transcript-answer-c1"]
            .appears(timeout: 10))
        XCTAssertFalse(card.descendants(matching: .any)["decision-timing-c1"].exists)
    }

    func testNoDeadlineAppearsOnceOnTodayAndDetail() {
        app.terminate()
        app.configureDemoLaunch()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        for id in ["c5", "c1", "c2"] {
            let question = app.buttons["home-message-\(id)"]
            XCTAssertTrue(question.appears(timeout: 5))
            question.swipeLeft()
        }
        let card = app.buttons["home-message-c3"]
        for _ in 0..<8 where !card.isHittable { app.swipeUp() }
        XCTAssertTrue(card.appears(timeout: 10))
        let ticket = app.descendants(matching: .any)["transcript-decision-c3"]
        XCTAssertEqual(ticket.staticTexts.matching(identifier: "No deadline").count, 1)
        let timing = app.descendants(matching: .any)["decision-timing-c3"]
        card.tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 5))
        XCTAssertEqual(timing.label.components(separatedBy: "No deadline").count - 1, 1)
    }

    func testResolvedDetailHasNoDefaultLine() {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_OPEN": "a1"])
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["decision-timing-a1"].exists)
    }

    func testNewMessageKeepsDraftTargetUntilBossSwitches() {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1",
                                 "HIBOSS_DEMO_TRANSCRIPT_NEWER_DELAY_MS": "15000"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let mode = app.buttons["session-composer-mode"]
        XCTAssertTrue(mode.appears(timeout: 10))
        mode.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Run migration?'")).firstMatch.tap()
        app.expandPinnedDecision("c1")
        let label = app.textFields["session-reply-draft"]
        XCTAssertTrue(label.appears(timeout: 10))
        let original = label.label
        XCTAssertTrue(original.hasPrefix("Reply:"))
        let field = app.textFields["session-reply-draft"]
        field.tap()
        field.typeText("Keep this draft")
        let switchTarget = app.buttons["Reply to the newer message"]
        XCTAssertTrue(switchTarget.appears(timeout: 20))
        XCTAssertEqual(label.label, original)
        XCTAssertEqual(field.value as? String, "Keep this draft")
        switchTarget.tap()
        XCTAssertEqual(label.label, "Reply: A newer release update.")
        XCTAssertEqual(field.value as? String, "Keep this draft")
        app.buttons["Send reply"].tap()
        XCTAssertTrue(app.staticTexts["reply-confirmation"].appears(timeout: 10))
        XCTAssertFalse(field.value as? String == "Keep this draft")
        let pending = app.descendants(matching: .any)["transcript-decision-c1"].buttons["Approve"]
        for _ in 0..<4 where !pending.exists { app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["transcript-decision-c1"].buttons["Approve"].exists,
                      "sending to the newer ordinary message must not answer the original decision")
    }

    func testReplyLabelsAreLocalizedInChinese() {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1"])
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchConfiguredDemo()
        let label = app.textFields["session-reply-draft"]
        XCTAssertTrue(label.appears(timeout: 10))
        XCTAssertTrue(label.label.hasPrefix("回复："))
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_EMPTY": "1"])
        app.launchConfiguredDemo()
        let mode = app.buttons["session-composer-mode"]
        XCTAssertTrue(mode.appears(timeout: 10))
        XCTAssertTrue(app.textFields["session-note-body"].exists)
        mode.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "回复对象：")).firstMatch.tap()
        XCTAssertTrue(label.appears(timeout: 10))
        XCTAssertTrue(label.label.hasPrefix("回复："))
    }

    private func keepReplyScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
