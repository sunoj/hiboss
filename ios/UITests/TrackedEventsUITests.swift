// Tracked events (channel templates) on the bot channel in configured demo mode: confirming a
// suggestion, editing then confirming, "Not now" hiding only the hint, turning off with exactly
// one confirmation (the chart card leaves), a viewer seeing no hint and no controls, and the
// states: nothing repeats → write by hand, unavailable, and a 409 showing the newer version.
// Exports TrackedEventsUITests. Dependencies: XCTest, TrackedEventsDriver, DemoLaunchSupport.

import XCTest

@MainActor
final class TrackedEventsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testConfirmingASuggestionTurnsItOn() {
        let driver = TrackedEventsDriver.launch("deploy")
        XCTAssertEqual(driver.infoButton.value as? String, "Suggestion waiting", "the dot on (i)")
        driver.openInfo()
        XCTAssertTrue(driver.waitLabel(driver.row("tpl-rollbacks"), contains: "Suggested"))
        driver.open("tpl-rollbacks")
        XCTAssertTrue(driver.element("template-sentences").appears(timeout: 5))
        XCTAssertTrue(driver.element("template-sentences").label.contains("is one rollback"))
        XCTAssertTrue(driver.element("template-preview").exists)
        driver.app.buttons["template-confirm"].tap()
        XCTAssertTrue(driver.waitLabel(driver.row("tpl-rollbacks"), contains: "Active"), driver.row("tpl-rollbacks").label)
        driver.closeInfo()
        XCTAssertFalse(driver.hint.exists, "nothing is waiting any more")
    }

    func testEditingThenConfirmingSavesTheNewName() {
        let driver = TrackedEventsDriver.launch("deploy")
        driver.openInfo()
        driver.open("tpl-rollbacks")
        driver.app.buttons["template-edit"].tap()
        let name = driver.app.textFields["template-name"]
        XCTAssertTrue(name.appears(timeout: 5))
        XCTAssertTrue(driver.element("template-preview").label.contains("Rollbacks"))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Rollbacks by service")
        driver.element("template-identity-from").tap()
        XCTAssertTrue(driver.waitLabel(driver.element("template-preview"), contains: "Rollbacks by service"))
        driver.app.buttons["template-form-confirm"].tap()
        let row = driver.row("tpl-rollbacks")
        XCTAssertTrue(driver.waitLabel(row, contains: "Rollbacks by service"), row.label)
        XCTAssertTrue(row.label.contains("Active"), row.label)
    }

    func testNotNowHidesTheHintAndKeepsTheSuggestion() {
        let driver = TrackedEventsDriver.launch("billing")
        XCTAssertTrue(driver.hint.appears(timeout: 10))
        driver.element("tracked-events-hint-review").tap()
        XCTAssertTrue(driver.element("template-sentences").appears(timeout: 5), "Review opens the proposal")
        driver.app.buttons["template-not-now"].tap()
        XCTAssertTrue(driver.waitLabel(driver.row("tpl-refunds"), contains: "Suggested"), "the suggestion stays listed")
        driver.closeInfo()
        XCTAssertTrue(driver.hint.disappears(timeout: 5))
        XCTAssertNotEqual(driver.infoButton.value as? String, "Suggestion waiting", "the dot goes too")
    }

    func testTurningOffAsksOnceAndRemovesTheCard() {
        let driver = TrackedEventsDriver.launch("deploy")
        let cards = driver.app.descendants(matching: .any).matching(identifier: "record-chart-card")
        XCTAssertTrue(cards.firstMatch.appears(timeout: 10))
        XCTAssertEqual(cards.count, 2)
        driver.openInfo()
        driver.open("tpl-deploys")
        driver.app.buttons["template-turn-off"].tap()
        let alert = driver.app.alerts.firstMatch
        XCTAssertTrue(alert.appears(timeout: 5))
        XCTAssertTrue(alert.label.contains("Turn off “Deploys”?"), alert.label)
        let message = alert.descendants(matching: .staticText)
            .matching(NSPredicate(format: "label CONTAINS 'rebuilds the last 24 hours'")).firstMatch
        XCTAssertTrue(message.exists, alert.debugDescription)
        alert.buttons["Turn off"].tap()
        XCTAssertTrue(driver.waitLabel(driver.element("template-status"), contains: "Off"))
        XCTAssertFalse(driver.app.alerts.firstMatch.appears(timeout: 1), "asked once")
        XCTAssertTrue(driver.app.buttons["template-turn-on"].exists)
        XCTAssertTrue(driver.app.buttons["template-delete"].exists, "delete only when off")
        driver.app.navigationBars.buttons.element(boundBy: 0).tap()
        driver.closeInfo()
        let one = NSPredicate { _, _ in cards.count == 1 }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: one, evaluatedWith: cards)], timeout: 5), .completed,
                       "the charts reload without Deploys")
    }

    func testViewerSeesNoHintAndNoControls() {
        let driver = TrackedEventsDriver.launch("billing", extra: ["HIBOSS_DEMO_BOT_ROLE": "viewer"])
        XCTAssertTrue(driver.element("record-chart-card").appears(timeout: 10))
        XCTAssertFalse(driver.hint.exists)
        XCTAssertNotEqual(driver.infoButton.value as? String, "Suggestion waiting")
        driver.openInfo()
        XCTAssertTrue(driver.row("tpl-refunds").appears(timeout: 5), "the list is readable")
        XCTAssertFalse(driver.element("tracked-events-suggest").exists)
        XCTAssertFalse(driver.element("tracked-events-write").exists)
        driver.open("tpl-refunds")
        XCTAssertTrue(driver.element("template-sentences").appears(timeout: 5))
        XCTAssertFalse(driver.app.buttons["template-confirm"].exists)
    }

    func testNothingRepeatsLeadsToWritingByHand() {
        let driver = TrackedEventsDriver.launch("deploy", extra: ["HIBOSS_DEMO_BOT_PROPOSE": "nothing_repeats"])
        driver.openInfo()
        driver.element("tracked-events-suggest").tap()
        XCTAssertTrue(driver.element("nothing-repeats").appears(timeout: 5))
        XCTAssertTrue(driver.app.staticTexts["Deploy rolled back"].appears(timeout: 5), "the closest shape")
        driver.app.buttons["nothing-repeats-write"].tap()
        let shape = driver.element("shape-Deploy rolled back")
        XCTAssertTrue(shape.appears(timeout: 5))
        shape.tap()
        driver.app.buttons["shapes-next"].tap()
        let name = driver.app.textFields["template-name"]
        XCTAssertTrue(name.appears(timeout: 5))
        XCTAssertEqual(name.value as? String, "Name", "the name starts empty")
        XCTAssertFalse(driver.app.buttons["template-form-confirm"].isEnabled, "a name is required")
        name.tap()
        name.typeText("Rollbacks done")
        driver.app.buttons["template-form-confirm"].tap()
        XCTAssertTrue(driver.element("channel-info-sheet").appears(timeout: 5))
        XCTAssertTrue(driver.app.staticTexts["Rollbacks done"].appears(timeout: 5))
    }

    func testUnavailableGreysSuggestWithItsReason() {
        let driver = TrackedEventsDriver.launch("deploy", extra: ["HIBOSS_DEMO_BOT_PROPOSE": "unavailable"])
        driver.openInfo()
        let suggest = driver.element("tracked-events-suggest")
        suggest.tap()
        XCTAssertTrue(driver.waitLabel(suggest, contains: "no Typesafe key"), suggest.label)
        XCTAssertFalse(suggest.isEnabled)
        driver.element("tracked-events-write").tap()
        XCTAssertTrue(driver.app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Suggestions are off'"))
            .firstMatch.appears(timeout: 5))
    }

    func testAChangedSuggestionShowsTheNewerVersion() {
        let driver = TrackedEventsDriver.launch("deploy", extra: ["HIBOSS_DEMO_BOT_CHANGED": "1"])
        driver.openInfo()
        driver.open("tpl-rollbacks")
        driver.app.buttons["template-confirm"].tap()
        XCTAssertTrue(driver.element("template-changed-notice").appears(timeout: 5))
        XCTAssertTrue(driver.app.navigationBars["Suggested: Service rollbacks"].appears(timeout: 5))
        driver.app.buttons["template-confirm"].tap()
        XCTAssertTrue(driver.waitLabel(driver.row("tpl-rollbacks"), contains: "Active"))
    }
}
