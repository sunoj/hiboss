// Settings › About › Display facts: the window size it reports is the window the test sees, so the
// values the boss reads from a device can be trusted. Exports DisplayFactsUITests.
// Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class DisplayFactsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testDisplayFactsReportThisWindowAndCopy() throws {
        let app = XCUIApplication()
        app.configureDemoLaunch([:])
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let settings = app.buttons["today-settings"]
        XCTAssertTrue(settings.appears(timeout: 15))
        settings.tap()
        let about = app.buttons["settings-about"].firstMatch
        for _ in 0..<6 where !about.isHittable { app.swipeUp() }
        about.tap()
        let facts = app.buttons["about-display-facts"]
        XCTAssertTrue(facts.appears(timeout: 5))
        facts.tap()
        XCTAssertTrue(app.buttons["settings-back"].appears(timeout: 5))
        let size = app.frame.size
        let window = "\(Int(size.width)) × \(Int(size.height))"
        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", window)).firstMatch
        XCTAssertTrue(row.appears(timeout: 5), "expected the window row to start with \(window)")
        captureDemoScreenshot(app, name: "display-facts", test: self)
        let copy = app.buttons["display-facts-copy"]
        copy.tap()
        XCTAssertEqual(copy.label, "Copied")
    }
}
