// Two-column Today and Sessions on a wide window (iPad mini landscape), with rotation and deep links.
// Exports: TwoColumnUITests, attaching "two-column-<appearance>-today|sessions" screenshots.
// Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class TwoColumnUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "two columns need a wide window")
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String: String] = [:], appearance: String = "Light") {
        app.configureDemoLaunch(extra)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
    }

    /// An iPad shows its tabs at the top, outside a tab bar element.
    private var sessionsTab: XCUIElement { app.buttons["Sessions"].firstMatch }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    func testTodayShowsTheSelectedDecisionBesideTheCardsAcrossRotation() {
        launch(["HIBOSS_DEMO_OPTION_MEDIA": "1"])
        let card = app.buttons["home-message-c1"]
        XCTAssertTrue(card.appears(timeout: 10))
        XCTAssertTrue(element("transcript-decision-c5").appears(timeout: 5),
                      "the wide layout selects the first ticket")
        let detail = element("decision-detail")
        XCTAssertFalse(detail.buttons["message-more-information"].exists)
        detail.buttons["Details"].tap()
        XCTAssertTrue(detail.staticTexts["Priority"].exists)
        detail.buttons["Hide details"].tap()
        XCTAssertFalse(card.isSelected)
        for option in ["Coarse grid", "Fine grid"] {
            let thumbnail = app.buttons["Open image for \(option)"]
            XCTAssertTrue(thumbnail.appears(timeout: 5))
            XCTAssertLessThanOrEqual(thumbnail.frame.maxY, app.buttons[option].frame.minY)
        }
        card.tap()
        XCTAssertTrue(element("transcript-decision-c1").appears(timeout: 5))
        XCTAssertFalse(element("transcript-decision-c5").exists)
        let question = app.buttons["decision-ticket-open"]
        XCTAssertTrue(question.appears(timeout: 5), "the decision opens in the detail column")
        XCTAssertLessThanOrEqual(card.frame.maxX, question.frame.minX)
        XCTAssertFalse(element("today-detail-placeholder").exists)
        XCTAssertTrue(card.isSelected, "the cards mark the decision on the right")
        XCTAssertTrue(card.isHittable, "the cards stay beside the detail, not under a sheet")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].appears(timeout: 5), "one column pushes it")
        XCTAssertTrue(app.staticTexts["message-question"].exists, "rotating keeps the selected decision")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element("today-detail-placeholder").disappears(timeout: 5))
        XCTAssertTrue(question.appears(timeout: 5), "rotating back keeps it in the column")
        XCTAssertTrue(element("transcript-decision-c1").exists)
        XCTAssertTrue(card.isHittable)
    }

    func testWideTodayOptionShowsReplyFailureWhileMessageStreamIsDown() {
        launch(["HIBOSS_DEMO_CONNECTION": "failed", "HIBOSS_DEMO_REPLY_FAILS": "1",
                "HIBOSS_DEMO_STABLE_DEADLINES": "1"])
        let status = app.staticTexts["home-connection-status"]
        XCTAssertTrue(status.appears(timeout: 5))
        XCTAssertEqual(status.label, "Can’t reach HiBoss")
        let detail = element("decision-detail")
        let choice = detail.buttons["Coarse grid"]
        XCTAssertTrue(choice.appears(timeout: 5))
        XCTAssertTrue(choice.isEnabled)
        XCTAssertTrue(detail.textFields["message-reply-draft"].isEnabled)
        choice.tap()
        XCTAssertTrue(detail.staticTexts["Couldn't send your reply — check your connection."].appears(timeout: 5))
        XCTAssertTrue(choice.isEnabled)
    }

    func testWorkingRowOpensInDetailAndSurvivesRotation() {
        launch(["HIBOSS_DEMO_EMPTY": "1"])
        let row = app.buttons["today-working-sess-deploy"].firstMatch
        XCTAssertTrue(row.appears(timeout: 10))
        row.tap()
        let title = app.buttons["session-title"]
        XCTAssertTrue(title.appears(timeout: 5))
        XCTAssertGreaterThan(title.frame.midX, app.frame.midX)
        XCTAssertTrue(row.isHittable)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].appears(timeout: 5))
        XCTAssertTrue(title.exists)
        XCUIDevice.shared.orientation = .landscapeLeft
        let rightColumn = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            row.isHittable && title.exists && title.frame.midX > self.app.frame.midX
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rightColumn], timeout: 5), .completed)
    }

    func testTodaySessionFeedKeepsTheTabs() {
        launch()
        let card = app.buttons["home-message-c5"]
        XCTAssertTrue(card.appears(timeout: 10))
        card.tap()
        let open = app.buttons["Open session"]
        XCTAssertTrue(open.appears(timeout: 5))
        open.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5), "the feed opens in the column")
        shot("two-column-today-session")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(sessionsTab.frame), "the Sessions tab lies on screen")
        sessionsTab.tap()
        assertFirstSessionIsOpen()
    }

    func testSessionsShowTheSelectedFeedBesideTheList() {
        launch()
        sessionsTab.tap()
        assertFirstSessionIsOpen()
        let deploy = app.buttons["activity-session-sess-deploy"]
        let payments = app.buttons["activity-session-sess-pay"]
        XCTAssertTrue(deploy.appears(timeout: 5))
        deploy.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5))
        XCTAssertTrue(deploy.isSelected, "the list marks the session on the right")
        XCTAssertTrue(payments.isHittable, "the list stays beside the feed")
        let live = app.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Connection: Live"))
        XCTAssertEqual(live.count, 1)
        assertTabsSwitchToToday()
        sessionsTab.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5), "the tab keeps its feed")
        payments.tap()
        XCTAssertTrue(app.navigationBars["payments-hotfix"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["session-title"].label.contains("payments"),
                      "a new selection replaces the title and feed")
    }

    private func assertFirstSessionIsOpen() {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'activity-session-'"))
        let first = rows.firstMatch
        let title = app.buttons["session-title"]
        XCTAssertTrue(title.appears(timeout: 10))
        XCTAssertTrue(first.isSelected)
        XCTAssertTrue(first.isHittable)
        XCTAssertLessThan(first.frame.maxX, title.frame.minX)
    }

    func testHistoryReplacesTheSessionListAndSwitchesSegmentsBesideTheThread() {
        launch()
        sessionsTab.tap()
        assertFirstSessionIsOpen()
        app.buttons["sessions-history"].tap()
        let segments = app.segmentedControls["history-segments"]
        XCTAssertTrue(segments.appears(timeout: 5))
        let thread = app.buttons["session-title"]
        XCTAssertTrue(thread.isHittable)
        XCTAssertLessThan(segments.frame.maxX, thread.frame.minX)
        segments.buttons["Completed"].tap()
        XCTAssertTrue(segments.buttons["Completed"].isSelected)
        let detail = app.scrollViews["decision-detail"]
        XCTAssertTrue(detail.appears(timeout: 8))
        segments.buttons["All messages"].tap()
        XCTAssertTrue(segments.buttons["All messages"].isSelected)
        shot("two-column-history")
    }

    func testSettingsKeepsTheRootBesideTheSelectedPage() {
        launch([:])
        app.buttons["today-settings"].tap()
        let connection = app.buttons["settings-connection"]
        let about = app.buttons["settings-about"]
        XCTAssertTrue(connection.appears(timeout: 8))
        XCTAssertTrue(connection.isSelected)
        about.tap()
        XCTAssertTrue(about.isSelected)
        let version = app.staticTexts["Version"].firstMatch
        XCTAssertTrue(version.appears(timeout: 5))
        XCTAssertLessThan(about.frame.maxX, version.frame.midX)
        XCTAssertFalse(app.buttons["settings-back"].exists)
        shot("settings-wide-about")
    }

    func testBoxSelectsTheFirstReferenceAndKeepsTheGridBesideItsDetail() {
        launch(["HIBOSS_TAB": "box"])
        let first = app.buttons["box-item-demo-agent-text"]
        let next = app.buttons["box-item-demo-image"]
        XCTAssertTrue(first.appears(timeout: 10))
        XCTAssertTrue(first.isSelected)
        next.tap()
        XCTAssertTrue(app.scrollViews["box-detail"].appears(timeout: 5))
        let preview = app.buttons["Open media"]
        XCTAssertTrue(preview.isHittable)
        XCTAssertLessThanOrEqual(next.frame.maxX, preview.frame.minX)
        XCTAssertTrue(next.isSelected)
        shot("two-column-box")
    }

    func testProgressOpensTheNewestPostAndKeepsTheTimelineBesideASelection() {
        launch(["HIBOSS_TAB": "progress"])
        let first = app.buttons["progress-row-pp-wide"]
        XCTAssertTrue(first.appears(timeout: 10))
        XCTAssertTrue(first.isSelected)
        let next = app.buttons["progress-row-pp-tall"]
        XCTAssertTrue(next.isHittable)
        next.tap()
        let detail = element("progress-detail-pp-tall")
        XCTAssertTrue(detail.appears(timeout: 5))
        XCTAssertLessThanOrEqual(next.frame.maxX, detail.frame.minX)
        XCTAssertTrue(next.isSelected)
        shot("two-column-progress")
    }

    func testEmptyDirectoryKeepsTheDetailPlaceholder() {
        launch(["HIBOSS_TAB": "sessions", "HIBOSS_DEMO_SESSIONS_EMPTY": "1"])
        XCTAssertTrue(app.staticTexts["No sessions yet"].appears(timeout: 10))
        XCTAssertTrue(element("sessions-detail-placeholder").exists)
    }

    /// A hidden tab bar can still report a hittable button, so switch tabs and check what shows.
    private func assertTabsSwitchToToday() {
        let today = app.buttons["Today"].firstMatch
        XCTAssertTrue(today.exists, "the tabs stay beside the feed")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(today.frame), "the Today tab lies on screen")
        today.tap()
        let card = app.buttons["home-message-c5"]
        XCTAssertTrue(card.appears(timeout: 5), "tapping Today switches tabs")
        XCTAssertTrue(element("transcript-decision-c5").exists)
        XCTAssertTrue(card.isHittable)
    }

    func testFoldKeepsTheAttachmentSheetAndReplyInTheSameThread() {
        launch(["HIBOSS_DEMO_SESSION": "1"])
        let draft = app.textFields["session-reply-draft"].firstMatch
        XCTAssertTrue(draft.appears(timeout: 10))
        draft.tap()
        draft.typeText("Keep this reply")
        let recipient = draft.label
        app.buttons["Attach from Box"].tap()
        let cancel = app.buttons["thread-attachment-cancel"].firstMatch
        shot("wide-session-attachment")
        XCTAssertTrue(cancel.appears(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(cancel.appears(timeout: 5))
        cancel.tap()
        XCTAssertTrue(draft.appears(timeout: 5))
        XCTAssertEqual(draft.value as? String, "Keep this reply")
        XCTAssertEqual(draft.label, recipient)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 5))
        XCTAssertEqual(draft.value as? String, "Keep this reply")
    }

    func testSessionDeepLinkLandsInTheDetailColumnAndSurvivesRotation() {
        launch(["HIBOSS_DEMO_SESSION": "1"])
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 10))
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].isSelected)

        XCUIDevice.shared.orientation = .portrait
        let back = app.navigationBars.firstMatch.buttons["Sessions"]
        XCTAssertTrue(back.appears(timeout: 5), "one column pushes the same feed")
        let row = app.buttons["activity-session-sess-deploy"]
        XCTAssertFalse(row.exists && row.isHittable, "the list is behind the pushed feed")
    }

    func testMessageNotificationLoadsTheMessageInTheDetailColumn() {
        // Held history makes the detail column fetch the message itself, as a cold notification does.
        launch(["HIBOSS_DEMO_NOTIFICATION_OPEN": "c1", "HIBOSS_DEMO_HISTORY_DELAY_MS": "60000",
                "HIBOSS_DEMO_REQUESTS_DELAY_MS": "60000", "HIBOSS_DEMO_MESSAGE_DELAY_MS": "3000"])
        let question = app.staticTexts["message-question"]
        XCTAssertTrue(question.appears(timeout: 20), "the held fetch renders in the detail column")
        XCTAssertFalse(app.navigationBars["Loading…"].exists)
        XCTAssertTrue(sessionsTab.isSelected)
        XCTAssertFalse(element("sessions-detail-placeholder").exists)
        XCTAssertTrue(element("sessions-history").isHittable, "the list stays beside the message")
        shot("two-column-message-notification")
    }

    /// The screen, not the app: an app screenshot in landscape comes back turned and cropped.
    private func shot(_ name: String) {
        retainScreenshot(XCUIScreen.main.screenshot(), named: name)
    }

    func testCaptureTwoColumnScreens() {
        for appearance in ["Light", "Dark"] {
            launch(appearance: appearance)
            let card = app.buttons["home-message-c5"]
            XCTAssertTrue(card.appears(timeout: 10))
            card.tap()
            XCTAssertTrue(app.buttons["decision-ticket-open"].appears(timeout: 5))
            shot("two-column-\(appearance)-today")
            sessionsTab.tap()
            app.buttons["activity-session-sess-deploy"].tap()
            XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5))
            shot("two-column-\(appearance)-sessions")
            let row = app.buttons["activity-session-sess-deploy"]
            row.swipeUp()
            XCTAssertTrue(app.buttons["sessions-history"].isHittable)
            shot("two-column-\(appearance)-sessions-scrolled")
            app.terminate()
        }
    }
}
