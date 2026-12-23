// Checks navigation from Today through the Watching wall to a panel and back.
// Dependencies: XCTest and the native panel demo fixtures.

import XCTest

final class TodayWatchingUITests: XCTestCase {
    @MainActor func testWatchingScreenOpensPanelDetail() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_NATIVE_PANEL": "1", "HIBOSS_DEMO_PANEL_ENDINGS": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let all = app.buttons["today-watching-all"].firstMatch
        XCTAssertTrue(all.appears(timeout: 10))
        for _ in 0..<8 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.label.hasPrefix("All "))
        all.tap()
        XCTAssertTrue(app.navigationBars["Watching"].appears(timeout: 5))
        app.buttons["watching-archived"].tap()
        XCTAssertTrue(app.navigationBars["Archived"].appears(timeout: 5))
        app.navigationBars["Archived"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Watching"].appears(timeout: 5))
        captureDemoScreenshot(app, name: "watching-wall", test: self)
        let needsInput = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Needs input")).firstMatch
        needsInput.tap()
        XCTAssertFalse(app.buttons["Acknowledge all"].exists)
        app.buttons["Now 3"].tap()
        app.buttons["Acknowledge all"].tap()
        let ended = app.buttons["Ended 2"].firstMatch
        XCTAssertTrue(ended.appears(timeout: 10))
        ended.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Build monitor'")).firstMatch.exists)
        captureDemoScreenshot(app, name: "watching-ended", test: self)
        app.buttons["Now 1"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release checklist")).firstMatch
        XCTAssertTrue(card.appears(timeout: 10))
        card.tap()
        XCTAssertTrue(app.navigationBars["Release checklist"].appears(timeout: 5))
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
        let open = app.buttons["panel-open-session"]
        XCTAssertTrue(open.appears(timeout: 5))
        open.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 8), "the panel opens its session")
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "a phone thread hides the tabs")
        captureDemoScreenshot(app, name: "panel-session", test: self)
        back.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Release checklist"].appears(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Today"].appears(timeout: 5), "the panel keeps the tabs")
        back.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Watching"].appears(timeout: 5))
    }
}
