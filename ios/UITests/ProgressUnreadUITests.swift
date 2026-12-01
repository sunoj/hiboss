// Verifies the Progress tab blue unread dot on launch and read-on-open behavior.
// Exports ProgressUnreadUITests covering Light/Dark rendering and clearing on tap.
// Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class ProgressUnreadUITests: XCTestCase {
    func testProgressUnreadDotAppearsAndClearsWhenOpened() {
        let app = launch("Light")
        let progressTab = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progressTab.appears(timeout: 10))
        let hasUnread = NSPredicate(format: "value CONTAINS %@", "Unread")
        let unreadExpectation = expectation(for: hasUnread, evaluatedWith: progressTab)
        wait(for: [unreadExpectation], timeout: 5)
        captureDemoScreenshot(app, name: "progress-unread-light", test: self)

        progressTab.tap()
        XCTAssertTrue(app.navigationBars["Progress"].appears(timeout: 10))
        app.tabBars.buttons["Today"].tap()
        let cleared = NSPredicate(format: "NOT (value CONTAINS %@)", "Unread")
        let clearExpectation = expectation(for: cleared, evaluatedWith: progressTab)
        wait(for: [clearExpectation], timeout: 5)
        captureDemoScreenshot(app, name: "progress-cleared-light", test: self)
    }

    func testProgressUnreadDotDarkAppearance() {
        let app = launch("Dark")
        let progressTab = app.tabBars.buttons["Progress"]
        XCTAssertTrue(progressTab.appears(timeout: 10))
        let hasUnread = NSPredicate(format: "value CONTAINS %@", "Unread")
        let unreadExpectation = expectation(for: hasUnread, evaluatedWith: progressTab)
        wait(for: [unreadExpectation], timeout: 5)
        captureDemoScreenshot(app, name: "progress-unread-dark", test: self)
    }

    private func launch(_ appearance: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_PROGRESS_UNREAD": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        return app
    }
}
