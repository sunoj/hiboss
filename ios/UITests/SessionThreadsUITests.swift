// Exercises session thread relationships, inline answers, reaction chips and appearance captures.
// Dependencies: XCTest and configured demo launches on the task's simulator.

import XCTest

final class SessionThreadsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testLightThreadsAndReactions() { captureConversation("Light") }
    func testDarkThreadsAndReactions() { captureConversation("Dark") }
    func testLargeTextThreadsAndReactions() { captureConversation("Light", largeText: true) }

    func testAnswerLeavesNeedsYouAndAppearsInConversation() {
        let app = launch("Light", empty: false)
        let decision = app.descendants(matching: .any)["transcript-decision-c5"]
        XCTAssertTrue(decision.appears(timeout: 10))
        XCTAssertTrue(decision.buttons["Coarse grid"].isHittable)
        let followup = app.descendants(matching: .any)["followup-pending-followup"]
        XCTAssertTrue(followup.staticTexts["I can keep the previous batch ready while you decide."].exists)
        XCTAssertLessThan(decision.frame.minY, followup.frame.minY)
        keep(app, "needs-you-light")
        decision.buttons["Coarse grid"].tap()
        let answer = app.descendants(matching: .any)["transcript-answer-c5"]
        for _ in 0..<8 where !answer.isHittable { app.swipeUp() }
        XCTAssertTrue(answer.appears(timeout: 10))
        XCTAssertFalse(decision.buttons["Coarse grid"].exists)
        XCTAssertTrue(app.textFields["session-reply-draft"].isEnabled)
        keep(app, "answered-light")
    }

    func testTappingAMergedUpdatePreviewOpensThatMessagesFullDetail() {
        let app = launch("Light", largeText: true)
        let preview = app.descendants(matching: .any)["session-message-preview"].firstMatch
        app.revealSessionControl(preview)
        keep(app, "update-preview")
        preview.tap()
        let title = app.staticTexts["message-question"]
        XCTAssertTrue(title.appears(timeout: 5))
        XCTAssertEqual(title.label, "The staging checks are green too.")
        let report = app.staticTexts.containing(
            NSPredicate(format: "label ENDSWITH %@", "The detailed report is ready for review.")
        ).firstMatch
        XCTAssertTrue(report.exists)
        keep(app, "update-detail")
        let image = app.buttons["message-attachment-open"]
        image.tap()
        let close = app.buttons["media-viewer-close"]
        XCTAssertTrue(close.appears(timeout: 5))
        close.tap()
        XCTAssertTrue(title.isHittable)
    }

    func testTappingTheTitleOfAnUpdateWithoutAPreviewOpensItsDetail() {
        let app = launch("Light")
        let title = "Release notes are ready."
        let row = app.staticTexts[title].firstMatch
        app.revealSessionControl(row)
        row.tap()
        let question = app.staticTexts["message-question"]
        XCTAssertTrue(question.appears(timeout: 5))
        XCTAssertEqual(question.label, title)
    }

    func testOpenSessionFromTranscriptMessageReturnsToTheOriginalTranscript() {
        let app = launch("Light")
        let row = app.staticTexts["Release notes are ready."].firstMatch
        app.revealSessionControl(row)
        let back = app.navigationBars.buttons["BackButton"]
        let hadBackButton = back.isHittable
        row.tap()
        let message = app.staticTexts["message-question"]
        XCTAssertTrue(message.appears(timeout: 5))
        let open = app.buttons["Open session"]
        for _ in 0..<6 where !open.isHittable { app.swipeUp() }
        XCTAssertTrue(open.isHittable)
        open.tap()
        let transcript = app.scrollViews["session-transcript"]
        XCTAssertTrue(transcript.appears(timeout: 5))
        XCTAssertTrue(message.disappears(timeout: 3))
        XCTAssertEqual(back.isHittable, hadBackButton)
        if hadBackButton {
            back.tap()
            XCTAssertTrue(transcript.disappears(timeout: 5))
            XCTAssertFalse(message.exists)
        }
    }

    func testReactionChipsAppearOnMessageDetail() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_THREADS": "1", "HIBOSS_DEMO_OPEN": "thread-followup"])
        app.launchConfiguredDemo()
        let reaction = app.staticTexts["reaction-thread-followup-👍"]
        XCTAssertTrue(reaction.appears(timeout: 10))
        XCTAssertEqual(reaction.label, "👍, 2 reactions")
        keep(app, "detail-reactions")
    }

    @MainActor
    func testCachedSessionRefreshKeepsThreadAndChoiceFrames() {
        let app = XCUIApplication()
        // Leave time to dismiss the resync alert and scroll through the cached transcript.
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1",
                                 "HIBOSS_DEMO_TRANSCRIPT_RESYNC_DELAY_MS": "15000",
                                 "HIBOSS_DEMO_TRANSCRIPT_REFRESH_DELAY_MS": "25000"])
        app.launchConfiguredDemo()
        let transcript = app.scrollViews["session-transcript"]
        let choices = ["Coarse grid", "Fine grid", "Keep the existing grid"].map { app.buttons[$0] }
        for choice in choices { XCTAssertTrue(choice.appears(timeout: 10)) }
        let initialFrames = choices.map { $0.frame }
        pullToRefresh(app)
        let notice = app.alerts["Transcript reloaded"]
        XCTAssertTrue(notice.appears(timeout: 25), "the stream must request a reload")
        notice.buttons["OK"].tap()
        let refreshing = transcript.staticTexts["list-stale-banner"]
        XCTAssertEqual(choices.map { $0.frame }, initialFrames)
        for _ in 0..<5 {
            if refreshing.exists && refreshing.isHittable { break }
            transcript.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(refreshing.isHittable, "refresh feedback appears at the end of the transcript")
        XCTAssertTrue(transcript.frame.contains(refreshing.frame))
        for choice in choices { XCTAssertTrue(choice.isEnabled) }
        XCTAssertFalse(app.descendants(matching: .any)["pending-rows"].exists)
        keep(app, "session-mid-refresh")
        XCTAssertTrue(refreshing.disappears(timeout: 30))
        keep(app, "session-after-refresh")
        for _ in 0..<5 {
            if choices.map({ $0.frame }) == initialFrames { break }
            transcript.swipeDown(velocity: .fast)
        }
        XCTAssertEqual(choices.map { $0.frame }, initialFrames)
    }

    func testNewMessageFollowsLiveAndJumpRestoresFollowing() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_EMPTY": "1",
                                 "HIBOSS_DEMO_THREADS": "1",
                                 "HIBOSS_DEMO_TRANSCRIPT_NEWER_DELAY_MS": "15000"])
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["Release notes are ready."].appears(timeout: 10))
        app.swipeUp()
        let incoming = app.staticTexts["A newer release update.\nMore context follows."]
        XCTAssertTrue(incoming.appears(timeout: 25))
        XCTAssertTrue(incoming.isHittable, "a new message stays visible while following live")
        app.swipeDown()
        let jump = app.buttons["jump-to-live"]
        XCTAssertTrue(jump.appears(timeout: 5))
        jump.tap()
        XCTAssertTrue(jump.disappears(timeout: 5))
        XCTAssertTrue(incoming.isHittable)
    }

    func testNewMessagePreservesTheVisibleHistoryUntilJump() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_EMPTY": "1",
                                 "HIBOSS_DEMO_THREADS": "1", "HIBOSS_DEMO_TRANSCRIPT_NEWER_DELAY_MS": "18000"])
        app.launchConfiguredDemo()
        let latest = app.descendants(matching: .any)["followup-thread-followup"]
        XCTAssertTrue(latest.appears(timeout: 10))
        keep(app, "chronological-initial-position")
        XCTAssertTrue(latest.isHittable, "A conversation opens at its latest message")
        app.scrollViews["session-transcript"].swipeDown()
        let older = app.staticTexts["Use the smaller release batch?"].firstMatch
        app.revealSessionControl(older)
        let jump = app.buttons["jump-to-live"]
        XCTAssertTrue(jump.appears(timeout: 5))
        let position = older.frame.minY
        let incoming = app.staticTexts["A newer release update.\nMore context follows."]
        XCTAssertTrue(incoming.appears(timeout: 25))
        XCTAssertEqual(older.frame.minY, position, accuracy: 3)
        XCTAssertFalse(incoming.isHittable)
        jump.tap()
        XCTAssertTrue(incoming.isHittable)
    }

    private func captureConversation(_ appearance: String, largeText: Bool = false) {
        let pending = launch(appearance, largeText: largeText, empty: false)
        XCTAssertTrue(pending.staticTexts["decision-ticket-question"].appears(timeout: 10))
        keep(pending, "\(appearance)-needs-you")
        pending.terminate()
        let app = launch(appearance, largeText: largeText)
        let root = app.descendants(matching: .any)["transcript-decision-thread-question"]
        XCTAssertTrue(root.appears(timeout: 10))
        XCTAssertTrue(root.staticTexts["Use the smaller release batch?"].exists)
        XCTAssertTrue(root.descendants(matching: .any)["transcript-answer-thread-question"].exists)
        let followup = app.descendants(matching: .any)["followup-thread-followup"]
        XCTAssertTrue(followup.exists)
        XCTAssertFalse(followup.staticTexts["orchestrator-01"].exists)
        let reaction = followup.staticTexts["reaction-thread-followup-👍"]
        app.revealSessionControl(reaction)
        XCTAssertTrue(reaction.isHittable)
        XCTAssertEqual(reaction.label, "👍, 2 reactions")
        keep(app, "\(appearance)-\(largeText ? "large" : "standard")-conversation")
        let merged = app.descendants(matching: .any)["thread-update-first"]
        let lastUpdate = merged.staticTexts["The staging checks are green too."]
        app.revealSessionControl(lastUpdate)
        XCTAssertTrue(merged.staticTexts["Release notes are ready."].exists)
        XCTAssertTrue(lastUpdate.isHittable)
        XCTAssertLessThan(root.frame.minY, lastUpdate.frame.minY)
        XCTAssertLessThan(lastUpdate.frame.minY, followup.frame.minY)
        XCTAssertEqual(merged.staticTexts.matching(identifier: "orchestrator-01").count, 1)
        // Short updates say everything in their preview, so a merged card offers no Show more.
        XCTAssertFalse(merged.buttons["session-message-more"].exists)
        keep(app, "\(appearance)-\(largeText ? "large" : "standard")-merged")
    }

    private func launch(_ appearance: String, largeText: Bool = false,
                        empty: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_THREADS": "1",
                                 "HIBOSS_DEMO_EMPTY": empty ? "1" : "0"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", appearance]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                    "UICTContentSizeCategoryAccessibilityL"]
        }
        app.launchConfiguredDemo()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        retainScreenshot(app.screenshot(), named: "threads-\(name)")
    }
}
