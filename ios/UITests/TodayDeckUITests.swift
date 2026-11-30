// Measures the Today deck and coverage states on iPhone and the folded Duo.
// Dependencies: XCTest and the configured Today demo launch.

import XCTest

@MainActor
final class TodayDeckUITests: XCTestCase {
    func testArabicDeckMirrorsTheChoicesAndSwipesToTheNextDecision() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_STABLE_DEADLINES": "1"])
        app.launchArguments = ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA",
                               "-AppleInterfaceStyle", "Light"]
        app.launchConfiguredDemo()
        let question = app.buttons["home-message-c5"]
        XCTAssertTrue(question.appears(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "A. ")).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "B. ")).firstMatch
        XCTAssertTrue(first.isHittable)
        XCTAssertGreaterThan(first.frame.midX, second.frame.midX)
        captureDemoScreenshot(app, name: "arabic-light-deck", test: self)
        question.swipeRight()
        XCTAssertTrue(app.buttons["home-message-c1"].appears(timeout: 5))
    }

    func testChineseAccessibilityChoicesStackAtTheContentWidth() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_STABLE_DEADLINES": "1"])
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.buttons["home-message-c5"].appears(timeout: 10))
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "A. ")).firstMatch
        let second = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "B. ")).firstMatch
        XCTAssertTrue(first.exists)
        XCTAssertTrue(second.exists)
        XCTAssertLessThanOrEqual(first.frame.maxY, second.frame.minY)
        XCTAssertEqual(first.frame.width, second.frame.width, accuracy: 2)
        for _ in 0..<4 where !first.isHittable { app.swipeUp() }
        XCTAssertTrue(first.isHittable)
        captureDemoScreenshot(app, name: "chinese-accessibility-deck", test: self)
    }

    func testThreeDecisionDeckKeepsEveryFirstOptionAndBothTilesAboveTheFold() {
        let app = launch([
            "HIBOSS_DEMO_RETIRED_ID": "c3",
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_PANELS_DEMO": "1"
        ])
        let question = app.buttons["home-message-c5"]
        XCTAssertTrue(question.appears(timeout: 12))
        let position = app.staticTexts["today-ticket-position"]
        XCTAssertEqual(position.label, "1 of 3")
        let window = app.windows.firstMatch.frame
        let tabBar = app.tabBars.firstMatch
        let contentBottom = tabBar.exists ? tabBar.frame.minY : window.maxY
        for element in [question, app.buttons["Coarse grid"], app.buttons["Fine grid"]] {
            XCTAssertTrue(element.isHittable)
            XCTAssertTrue(window.contains(element.frame))
            XCTAssertLessThanOrEqual(element.frame.maxY, contentBottom)
        }

        let details = app.buttons["Details"]
        XCTAssertTrue(details.isHittable)
        // Layout lands on device pixels, so a 44 pt minimum can measure 43.99999999999997 on a 3x screen.
        XCTAssertGreaterThanOrEqual(details.frame.height, 44 - 0.01)

        let watching = app.descendants(matching: .any)["today-watching"].firstMatch
        XCTAssertTrue(watching.appears(timeout: 10))
        let tiles = watching.buttons.allElementsBoundByIndex.filter { $0.identifier != "today-watching-all" }
        XCTAssertEqual(tiles.count, 2)
        XCTAssertGreaterThanOrEqual(watching.buttons["today-watching-all"].frame.height, 44 - 0.01)
        for tile in tiles { XCTAssertLessThan(tile.frame.minY, contentBottom) }
        XCTAssertEqual(tiles.first?.frame.minY, tiles.last?.frame.minY)
        if window.size == CGSize(width: 466, height: 678), let rightTile = tiles.last {
            let connection = app.buttons["today-connection"]
            XCTAssertTrue(connection.isHittable)
            XCTAssertGreaterThan(connection.frame.midX, rightTile.frame.maxX)
        }
        evidence(app, "today-deck", [question, app.buttons["Coarse grid"], app.buttons["Fine grid"]] + tiles)

        question.swipeLeft()
        XCTAssertTrue(app.buttons["home-message-c1"].appears(timeout: 5))
        XCTAssertEqual(position.label, "2 of 3")
        evidence(app, "today-second-ticket", [app.buttons["home-message-c1"]])
    }

    func testCheckingAndAllClearShareTopAndHeight() {
        let app = launch(["HIBOSS_DEMO_EMPTY": "1", "HIBOSS_DEMO_PANELS_DELAY_MS": "15000"])
        let checking = app.descendants(matching: .any)["today-checking"].firstMatch
        XCTAssertTrue(checking.appears(timeout: 8))
        let before = checking.frame
        evidence(app, "today-checking", [checking])
        let clear = app.descendants(matching: .any)["today-all-clear"].firstMatch
        XCTAssertTrue(clear.appears(timeout: 20))
        XCTAssertEqual(before.minY, clear.frame.minY, accuracy: 1)
        XCTAssertEqual(before.height, clear.frame.height, accuracy: 1)
        XCTAssertEqual(clear.frame.height, 84, accuracy: 1)
        evidence(app, "today-all-clear", [clear])
    }

    func testDeckPositionAndSwipeCountExcludeTheQuestionnaireInTheBadge() {
        let app = launch([
            "HIBOSS_DEMO_RETIRED_ID": "c2,c3",
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_DEMO_NATIVE_PANEL": "1"
        ])
        let questionnaires = app.staticTexts["today-ticket-questionnaire-summary"]
        XCTAssertTrue(questionnaires.appears(timeout: 10))
        XCTAssertEqual(questionnaires.label, "1 questionnaire below")
        XCTAssertEqual(app.staticTexts["today-ticket-position"].label, "1 of 2")
        XCTAssertTrue(app.staticTexts["Swipe for 1 more:"].exists)
        XCTAssertTrue(app.staticTexts["3 need you"].exists)
        let today = app.tabBars.buttons["Today"].firstMatch
        if app.windows.firstMatch.frame.size != CGSize(width: 466, height: 678) {
            XCTAssertTrue(today.exists)
            let three = ".*\\b3\\b.*"
            let badge = NSPredicate(format: "value MATCHES %@ OR label MATCHES %@", three, three)
            XCTAssertTrue(badge.evaluate(with: today), "Today tab badge should include the questionnaire")
        }
        XCTAssertTrue(app.staticTexts["Release checklist"].exists)
    }

    /// A reply that lands after the boss swiped on does not pull the deck back to the answered ticket.
    func testSwipeDuringReplyKeepsOtherChoicesLockedUntilTheReplyLands() {
        let app = launch([
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_DEMO_REPLY_DELAY_MS": "10000"
        ])
        let first = app.buttons["Coarse grid"]
        XCTAssertTrue(first.appears(timeout: 10))
        first.tap()
        app.buttons["home-message-c5"].swipeLeft()
        let second = app.buttons["Approve"]
        XCTAssertTrue(second.appears(timeout: 5))
        XCTAssertFalse(second.isEnabled)
        let canAnswer = NSPredicate { _, _ in second.exists && second.isEnabled }
        let enabled = XCTNSPredicateExpectation(predicate: canAnswer, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 15), .completed)
        XCTAssertFalse(app.descendants(matching: .any)["today-ticket-resolved"].exists)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
    }

    /// Answering the ticket on screen settles it in place with "Reply sent.", then the next one rises.
    func testLocalAnswerSettlesInPlaceThenAdvances() {
        let app = launch(["HIBOSS_DEMO_STABLE_DEADLINES": "1"])
        let first = app.buttons["Coarse grid"]
        XCTAssertTrue(first.appears(timeout: 10))
        first.tap()
        let resolved = app.descendants(matching: .any)["today-ticket-resolved"].firstMatch
        XCTAssertTrue(resolved.appears(timeout: 8))
        let chosen = resolved.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Coarse grid")).firstMatch
        XCTAssertTrue(chosen.waitUntilSelected(), resolved.debugDescription)
        let attribution = app.descendants(matching: .any)["today-ticket-attribution"].firstMatch
        XCTAssertTrue(attribution.label.contains("Reply sent."), attribution.label)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: resolved)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
    }

    /// An answer from another device settles the ticket in place, names the device, then the next one rises.
    func testAnswerOnAnotherDeviceShowsWhoAnsweredThenAdvances() {
        let app = launch(["HIBOSS_DEMO_STABLE_DEADLINES": "1", "HIBOSS_DEMO_REMOTE_ANSWER_MS": "4000"])
        XCTAssertTrue(app.buttons["Coarse grid"].appears(timeout: 10))
        let attribution = app.descendants(matching: .any)["today-ticket-attribution"].firstMatch
        XCTAssertTrue(attribution.appears(timeout: 10))
        XCTAssertTrue(attribution.label.contains("Answered on Mac mini"), attribution.label)
        let chosen = app.descendants(matching: .any)["today-ticket-resolved"].descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Fine grid")).firstMatch
        XCTAssertTrue(chosen.waitUntilSelected())
        XCTAssertFalse(app.buttons["Coarse grid"].exists, "a settled ticket offers no live choices")
        captureDemoScreenshot(app, name: "today-answered-elsewhere", test: self)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: attribution)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 6), .completed)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
        XCTAssertTrue(app.staticTexts["today-ticket-position"].label.hasPrefix("1 of"))
    }

    /// After the last ticket settles, a new decision shows as itself, never as a replay of the answered one.
    func testNewDecisionAfterAnEmptiedDeckIsNotAReplay() {
        let app = launch(["HIBOSS_DEMO_STABLE_DEADLINES": "1", "HIBOSS_DEMO_RETIRED_ID": "c2,c3",
                          "HIBOSS_DEMO_REMOTE_ANSWER_MS": "3000", "HIBOSS_DEMO_LATE_DECISION_MS": "9000"])
        XCTAssertTrue(app.buttons["Coarse grid"].appears(timeout: 10))
        let resolved = app.descendants(matching: .any)["today-ticket-resolved"].firstMatch
        XCTAssertTrue(resolved.appears(timeout: 8))
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: resolved)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 6), .completed)
        // Watch continuously from the emptied deck until the new ticket has been up a while:
        // a replay of the answered ticket shows before the new one does.
        let approve = app.buttons["Approve"]
        var approveSince: Date?
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            XCTAssertFalse(resolved.exists, "the answered grid ticket replayed")
            if resolved.exists { break }
            if approveSince == nil, approve.exists { approveSince = Date() }
            if let since = approveSince, Date().timeIntervalSince(since) > 3 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertNotNil(approveSince, "the late decision arrives")
        XCTAssertTrue(approve.isEnabled)
    }

    func testDeadlineLeavesAReadOnlyRowUntilServerReconciliation() {
        let app = launch([
            "HIBOSS_DEMO_RETIRED_ID": "c1,c2,c3",
            "HIBOSS_DEMO_GRID_DEADLINE_SECONDS": "12"
        ])
        let choice = app.buttons["Fine grid"]
        XCTAssertTrue(choice.appears(timeout: 8))
        XCTAssertTrue(choice.isEnabled)
        let expired = app.staticTexts["today-expired-c5"]
        XCTAssertTrue(expired.appears(timeout: 16))
        XCTAssertTrue(expired.label.hasPrefix("Expired at"))
        XCTAssertTrue(expired.label.hasSuffix("waiting for the outcome"))
        XCTAssertFalse(choice.exists)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
        XCTAssertFalse(app.buttons["Details"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
    }

    func testAnswerLeavesOneDeckCardAndAnExpiredRow() {
        let app = launch([
            "HIBOSS_DEMO_RETIRED_ID": "c3",
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_DEMO_GRID_DEADLINE_SECONDS": "12"
        ])
        let position = app.staticTexts["today-ticket-position"]
        XCTAssertTrue(position.appears(timeout: 8))
        XCTAssertEqual(position.label, "1 of 3")
        let expired = app.staticTexts["today-expired-c5"]
        XCTAssertTrue(expired.appears(timeout: 16))
        XCTAssertEqual(position.label, "1 of 2")

        let choice = app.buttons["Approve"]
        XCTAssertTrue(choice.isHittable)
        choice.tap()
        let remaining = app.staticTexts.matching(identifier: "today-ticket-position")
            .matching(NSPredicate(format: "label == %@", "1 of 1")).firstMatch
        XCTAssertTrue(remaining.appears(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["today-ticket-swipe-summary"].exists)
        XCTAssertTrue(app.staticTexts["1 need you"].exists)
        let today = app.tabBars.buttons["Today"].firstMatch
        if today.exists {
            let one = ".*\\b1\\b.*"
            let badge = NSPredicate(format: "value MATCHES %@ OR label MATCHES %@", one, one)
            XCTAssertTrue(badge.evaluate(with: today), "Today tab badge should count one actionable decision")
        }
        XCTAssertTrue(expired.exists)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
    }

    func testMediaTicketFitsQuestionImagesAndEveryChoiceWithoutScrolling() {
        let app = launch([
            "HIBOSS_DEMO_RETIRED_ID": "c3",
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_DEMO_OPTION_MEDIA": "1"
        ])
        let question = app.buttons["home-message-c5"]
        XCTAssertTrue(question.appears(timeout: 10))
        let images = ["Coarse grid", "Fine grid"].map { app.buttons["Open image for \($0)"] }
        let choices = ["Coarse grid", "Fine grid"].map { app.buttons[$0] }
        let window = app.windows.firstMatch.frame
        let bar = app.tabBars.firstMatch
        let contentBottom = bar.exists ? bar.frame.minY : window.maxY
        let contentTop = app.navigationBars.firstMatch.exists
            ? app.navigationBars.firstMatch.frame.maxY : window.minY
        let elements = [question] + images + choices
        for element in elements {
            XCTAssertTrue(element.isHittable, element.identifier)
            XCTAssertTrue(window.contains(element.frame), element.identifier)
            XCTAssertGreaterThanOrEqual(element.frame.minY, contentTop, element.identifier)
            XCTAssertLessThanOrEqual(element.frame.maxY, contentBottom, element.identifier)
        }
        for (image, choice) in zip(images, choices) {
            XCTAssertLessThanOrEqual(question.frame.maxY, image.frame.minY)
            XCTAssertLessThanOrEqual(image.frame.maxY, choice.frame.minY)
        }
        evidence(app, "today-deck-media", elements)
    }

    func testFailedReplyUnlocksChoicesOnAnotherCard() {
        let app = launch([
            "HIBOSS_DEMO_STABLE_DEADLINES": "1",
            "HIBOSS_DEMO_REPLY_DELAY_MS": "10000",
            "HIBOSS_DEMO_REPLY_FAILS": "1"
        ])
        let first = app.buttons["Coarse grid"]
        XCTAssertTrue(first.appears(timeout: 10))
        first.tap()
        app.buttons["home-message-c5"].swipeLeft()
        let second = app.buttons["Approve"]
        XCTAssertTrue(second.appears(timeout: 5))
        XCTAssertFalse(second.isEnabled)

        let alert = app.alerts["Heads up"]
        XCTAssertTrue(alert.appears(timeout: 12))
        alert.buttons["OK"].tap()
        XCTAssertTrue(second.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["today-ticket-resolved"].exists)
        app.buttons["home-message-c1"].swipeRight()
        XCTAssertTrue(first.appears(timeout: 5))
        XCTAssertTrue(first.isEnabled)
    }

    private func launch(_ environment: [String: String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.configureDemoLaunch(environment)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", "Dark"]
        app.launchConfiguredDemo()
        return app
    }

    private func evidence(_ app: XCUIApplication, _ name: String, _ elements: [XCUIElement]) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let frames = elements.map { "\($0.identifier) \($0.frame)" }.joined(separator: "\n")
        let tabBar = app.tabBars.firstMatch
        let navigation = tabBar.exists ? "Tab bar \(tabBar.frame)" : "Side rail (no tab bar element)"
        let attachment = XCTAttachment(string: "Window \(app.windows.firstMatch.frame)\n"
            + navigation + "\n" + frames)
        attachment.name = "\(name)-frames"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElement {
    /// The selected trait lands a frame after the settled ticket appears.
    func waitUntilSelected(timeout: TimeInterval = 3) -> Bool {
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: self)
        return XCTWaiter.wait(for: [selected], timeout: timeout) == .completed
    }
}
