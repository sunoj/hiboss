// Checks navigation from Today through the Watching wall to a panel and back.
// Dependencies: XCTest and the native panel demo fixtures.

import XCTest

final class TodayWatchingUITests: XCTestCase {
    func testWatchingScreenOpensPanelDetail() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_NATIVE_PANEL": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let all = app.buttons["today-watching-all"].firstMatch
        XCTAssertTrue(all.appears(timeout: 10))
        for _ in 0..<8 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.label.hasPrefix("All "))
        all.tap()
        XCTAssertTrue(app.navigationBars["Watching"].appears(timeout: 5))
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Release checklist")).firstMatch
        XCTAssertTrue(card.appears(timeout: 10))
        card.tap()
        XCTAssertTrue(app.navigationBars["Release checklist"].appears(timeout: 5))
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
        back.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Watching"].appears(timeout: 5))
    }
}
