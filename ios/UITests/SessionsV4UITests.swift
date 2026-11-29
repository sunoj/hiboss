// Exercises phase B session search, replies, Box filters, and decision sheet navigation.
// Exports SessionsV4UITests with retained light/dark evidence of each changed screen.
// Dependencies: XCTest and launchConfiguredDemo with offline production service boundaries.

import XCTest

@MainActor
final class SessionsV4UITests: XCTestCase {
    private func launch(_ appearance: String = "Light", extra: [String: String] = [:],
                        arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(extra)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", appearance] + arguments
        app.launchConfiguredDemo()
        return app
    }

    func testRetiredDecisionIsReadOnlyInDeepLinkedDetailAndThread() {
        let app = launch(extra: ["HIBOSS_DEMO_OPEN": "c3", "HIBOSS_DEMO_RETIRED_ID": "c3"])
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["No longer open"].appears(timeout: 10))
        XCTAssertFalse(app.buttons["Provide"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["message-reply-draft"].exists)
        let open = app.buttons["Open session"]
        for _ in 0..<8 where !open.isHittable { app.swipeUp() }
        open.tap()
        let bubble = app.descendants(matching: .any)["transcript-decision-c3"]
        XCTAssertTrue(bubble.appears(timeout: 10))
        XCTAssertTrue(bubble.staticTexts["No longer open"].exists)
        XCTAssertFalse(bubble.buttons["Provide"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "retired-thread"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testCheckingDetailAndComposerWaitForRequiredInputs() {
        let app = launch(extra: ["HIBOSS_DEMO_OPEN": "c1", "HIBOSS_DEMO_REQUESTS_DELAY_MS": "20000"])
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        XCTAssertTrue(app.buttons["Checking…"].exists)
        XCTAssertFalse(app.buttons["Checking…"].isEnabled)
        XCTAssertFalse(app.buttons["Approve"].exists)
        let open = app.buttons["Open session"]
        for _ in 0..<8 where !open.isHittable { app.swipeUp() }
        open.tap()
        let target = app.textFields["session-reply-draft"]
        XCTAssertTrue(target.appears(timeout: 10))
        XCTAssertEqual(target.label, "Checking…")
        XCTAssertFalse(app.textFields["session-reply-draft"].isEnabled)
        XCTAssertFalse(app.buttons["Attach from Box"].isEnabled)
        XCTAssertTrue(app.textFields["session-reply-draft"].appears(timeout: 25))
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: enabled,
            evaluatedWith: app.textFields["session-reply-draft"])], timeout: 25), .completed)
        XCTAssertTrue(app.textFields["session-reply-draft"].label.hasPrefix("Reply:"))
    }

    func testTodayShowsCheckingBeforeRequiredInputsLoad() {
        let app = launch(extra: ["HIBOSS_DEMO_REQUESTS_DELAY_MS": "20000"])
        let checking = app.descendants(matching: .any)["today-checking"].firstMatch
        XCTAssertTrue(checking.appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["Checking for questions…"].exists)
        XCTAssertFalse(app.staticTexts["0 need you"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
    }

    func testLightScreens() { capture("Light") }
    func testDarkScreens() { capture("Dark") }

    private func capture(_ appearance: String) {
        continueAfterFailure = false
        var app = launch(appearance)
        XCTAssertTrue(app.buttons["home-message-c5"].appears(timeout: 10))
        app.tabBars.buttons["Sessions"].tap()
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        let row = app.buttons["activity-session-sess-deploy"].label
        // The row names the state; the deadline is not repeated as a countdown in the list.
        XCTAssertTrue(row.contains("Needs you"), "the open decision reads as needing the boss: \(row)")
        XCTAssertFalse(row.contains(" left"), "no countdown in the session list: \(row)")
        shot(app, "\(appearance)-sessions")
        app.buttons["activity-session-sess-deploy"].tap()
        app.openSessionDetails()
        XCTAssertTrue(app.staticTexts["Mac mini"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["Preparing the release"].exists)
        app.buttons["Close"].tap()
        app.expandPinnedDecision("c1")
        let open = app.descendants(matching: .any)["transcript-decision-c1"]
        for _ in 0..<8 where !open.buttons["Approve"].isHittable { app.swipeUp() }
        XCTAssertTrue(open.buttons["Approve"].isHittable)
        shot(app, "\(appearance)-thread-open")
        app.revealSessionControl(open.buttons["Approve"])
        open.buttons["Approve"].tap()
        let resolved = app.descendants(matching: .any)["transcript-answer-c1"]
        for _ in 0..<4 where !resolved.isHittable { app.swipeUp() }
        XCTAssertTrue(resolved.appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["reply-confirmation"].disappears(timeout: 5))
        XCTAssertTrue(resolved.isHittable)
        shot(app, "\(appearance)-thread-resolved")
        app.openSessionHistory()
        XCTAssertTrue(app.navigationBars["Messages"].appears(timeout: 5))
        app.tabBars.buttons["Box"].tap()
        XCTAssertTrue(app.buttons["box-item-demo-agent-text"].appears(timeout: 10))
        let title = app.navigationBars["Box"].staticTexts["Box"]
        XCTAssertGreaterThanOrEqual(title.frame.height, 35, "Box uses the native large title")
        XCTAssertTrue(app.buttons["box-filter-all"].isSelected)
        shot(app, "\(appearance)-box")
        app.terminate()
        app = launch(appearance, extra: ["HIBOSS_DEMO_ATTACHMENTS": "1", "HIBOSS_DEMO_SESSION": "1"])
        XCTAssertTrue(app.images["message-attachment-image"].firstMatch.appears(timeout: 10))
        shot(app, "\(appearance)-thread-image")
        app.terminate()
        app = launch(appearance)
        let first = app.buttons["home-message-c5"]
        XCTAssertTrue(first.appears(timeout: 10))
        first.swipeLeft()
        let decision = app.buttons["home-message-c1"]
        XCTAssertTrue(decision.appears(timeout: 10))
        for _ in 0..<8 where !decision.isHittable { app.swipeUp() }
        decision.tap()
        XCTAssertTrue(app.staticTexts["decision-facts"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["Reject"].appears(timeout: 5))
        shot(app, "\(appearance)-decision-detail")
        app.terminate()
    }

    func testSessionSearchFindsMessagesAndThreadHistoryRemainsReachable() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["Sessions"].appears(timeout: 10))
        app.tabBars.buttons["Sessions"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.appears(timeout: 5))
        search.tap()
        search.typeText("DROP")
        let result = app.buttons["session-search-message-c1"]
        XCTAssertTrue(result.appears(timeout: 5))
        result.tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 5))
    }

    func testSearchShowsAnEmptyResultAndRestoresTheDirectory() {
        let app = launch()
        app.buttons["Sessions"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zzz-unmatched-session")
        XCTAssertTrue(app.descendants(matching: .any)["sessions-search-empty"].appears(timeout: 5))
        search.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 5))
    }

    func testReplyCanAttachBoxReferenceAndSendInSession() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1"])
        let field = app.textFields["session-reply-draft"].firstMatch
        XCTAssertTrue(field.appears(timeout: 10))
        let displayedTarget = field.label
        XCTAssertTrue(displayedTarget.contains("Which release banner grid"))
        app.buttons["Attach from Box"].tap()
        let item = app.buttons["box-item-demo-agent-text"]
        XCTAssertTrue(item.appears(timeout: 10))
        item.tap()
        XCTAssertTrue((field.value as? String)?.contains("box:demo-agent-text") == true)
        XCTAssertEqual(field.label, displayedTarget, "Attaching must retain the displayed decision")
        app.buttons["Send reply"].tap()
        XCTAssertTrue(app.staticTexts["reply-confirmation"].appears(timeout: 10))
        XCTAssertFalse((field.value as? String)?.contains("box:demo-agent-text") == true)
        let outgoing = app.descendants(matching: .any).matching(identifier: "session-bubble-outgoing")
            .descendants(matching: .staticText)
            .matching(NSPredicate(format: "label CONTAINS 'box:demo-agent-text'")).firstMatch
        for _ in 0..<4 where !outgoing.isHittable { app.swipeUp() }
        XCTAssertTrue(outgoing.appears(timeout: 10), "the receipt must appear in this thread")
        XCTAssertTrue(outgoing.isHittable)
    }

    func testBoxGridTilesFitScreenWithoutOverlap() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["Box"].appears(timeout: 10))
        app.tabBars.buttons["Box"].tap()
        let agent = app.buttons["box-item-demo-agent-text"]
        let image = app.buttons["box-item-demo-image"]
        XCTAssertTrue(image.appears(timeout: 10))
        XCTAssertGreaterThanOrEqual(agent.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(image.frame.maxX, app.frame.maxX)
        XCTAssertLessThanOrEqual(agent.frame.maxX, image.frame.minX)
        XCTAssertEqual(agent.frame.minY, image.frame.minY, accuracy: 2)
    }

    func testFastTranscriptLoadLeavesLoadingState() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1"])
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 10))
        let connection = app.buttons["session-connection"]
        let connected = NSPredicate(format: "label == %@", "Connection: Live")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: connected, evaluatedWith: connection)],
                                      timeout: 5), .completed)
        app.expandPinnedDecision("c1")
        XCTAssertTrue(app.buttons["Approve"].exists)
        let transcript = app.scrollViews["session-transcript"]
        for _ in 0..<5 { transcript.swipeUp(velocity: .fast) }
        XCTAssertTrue(transcript.staticTexts["list-stale-banner"].disappears(timeout: 5))
    }

    func testThreadRemainsUsableAtAccessibilityTextSize() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1"], arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let field = app.textFields["session-reply-draft"]
        XCTAssertTrue(field.appears(timeout: 10))
        XCTAssertTrue(field.isHittable)
        XCTAssertLessThanOrEqual(field.frame.maxX, app.frame.maxX)
        XCTAssertTrue(app.buttons["session-title"].isHittable)
        let coarse = app.buttons["Coarse grid"]
        XCTAssertTrue(coarse.appears(timeout: 5))
        XCTAssertEqual(coarse.label, "A. Coarse grid. Larger blocks emphasize each announcement.")
        XCTAssertEqual(coarse.value as? String, "Default")
        for name in ["Coarse grid", "Fine grid", "Keep the existing grid"] {
            let tile = app.buttons[name]
            app.revealSessionControl(tile)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(tile.frame))
            XCTAssertTrue(tile.isHittable)
        }
        app.openSessionDetails()
        let facts = app.buttons["Session facts"]
        XCTAssertTrue(facts.isHittable)
    }

    func testAutomaticDefaultNeverClaimsApproval() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_OPTION_MEDIA": "automatic"])
        let banner = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS 'Default picked · not approval'"
        )).firstMatch
        XCTAssertTrue(banner.appears(timeout: 10))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You chose'"))
            .firstMatch.exists)
    }

    func testSessionPanelKeepsQuestionnaireReachable() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_NATIVE_PANEL": "1"])
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 10))
        let panel = app.descendants(matching: .any)
            .matching(identifier: "session-panel-demo-panel").firstMatch
        let composer = app.descendants(matching: .any)["session-reply-composer"]
        for _ in 0..<8 where !panel.exists || !panel.isHittable
            || panel.frame.maxY > composer.frame.minY { app.swipeUp() }
        XCTAssertTrue(panel.appears(timeout: 10))
        XCTAssertLessThanOrEqual(panel.frame.maxY, composer.frame.minY)
        panel.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Submit checklist"].appears(timeout: 10))
        XCTAssertTrue(app.buttons["Panel actions"].exists)
    }

    func testReplyWithoutAnAgentMessageIsDisabledWithAnExplanation() {
        let app = launch(extra: ["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_TEXT_ASK": "1"])
        XCTAssertTrue(app.textFields["session-note-body"].appears(timeout: 10))
        XCTAssertTrue(app.buttons["session-composer-mode"].label.contains("Leave a note for session"))
        XCTAssertFalse(app.buttons["send-session-note"].isEnabled)
        XCTAssertTrue(app.buttons["Add images"].isEnabled)
    }

    func testBoxFiltersAndSearchIncludeOlderPages() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["Box"].appears(timeout: 10))
        app.tabBars.buttons["Box"].tap()
        app.tapBoxChip("box-author-agents")
        XCTAssertTrue(app.buttons["box-item-demo-agent-text"].appears(timeout: 5))
        XCTAssertFalse(app.buttons["box-item-demo-image"].exists)
        app.tapBoxChip("box-author-mine")
        XCTAssertTrue(app.buttons["box-item-demo-image"].appears(timeout: 5))
        XCTAssertFalse(app.buttons["box-item-demo-agent-text"].exists)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Saved reference 20")
        XCTAssertTrue(app.buttons["box-item-demo-text-20"].appears(timeout: 10))
    }

    func testDecisionSheetOpensSessionAndKeepsFactsAndDefaultVisible() {
        let app = launch()
        XCTAssertTrue(app.buttons["home-message-c5"].appears(timeout: 10))
        app.buttons["home-message-c5"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["decision-provenance"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["decision-facts"].exists)
        let timing = app.scrollViews["decision-detail"].descendants(matching: .any)
            .matching(identifier: "decision-timing-c5").firstMatch
        for _ in 0..<8 where !timing.isHittable { app.swipeUp() }
        XCTAssertTrue(timing.label.contains("That is not approval."))
        let open = app.buttons["Open session"]
        for _ in 0..<8 where !open.isHittable { app.swipeUp() }
        open.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["Attach from Box"].exists)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        XCTAssertTrue(app.staticTexts["Refreshing. Showing earlier results."].disappears(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "v4-b-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
