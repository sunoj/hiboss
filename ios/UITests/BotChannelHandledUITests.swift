// Handled alerts on iPhone in configured demo mode (the alerting bot, uptime-watch): marking both alerts
// handled clears the alert from the session list row, and Undo on the newest brings it back. Captures
// the list row and the channel before and after, light and dark. Exports BotChannelHandledUITests.
// Dependencies: XCTest, DemoLaunchSupport.

import XCTest

@MainActor
final class BotChannelHandledUITests: XCTestCase {
    private let newest = "api.example.test is down"
    private let older = "Disk usage 91% on db-1"

    override func setUpWithError() throws { continueAfterFailure = false }

    func testMarkingHandledClearsTheListRowAndUndoRestoresIt() {
        for appearance in ["Light", "Dark"] {
            let app = XCUIApplication()
            app.configureDemoLaunch(["HIBOSS_DEMO_BOT": "alerts"])
            app.launchArguments += ["-AppleLanguages", "(en)", "-AppleInterfaceStyle", appearance]
            app.launchConfiguredDemo()
            XCTAssertTrue(app.descendants(matching: .any)["bot-channel"].firstMatch.appears(timeout: 15))
            let row = showList(app)
            XCTAssertTrue(waitFor(row) { $0.label.contains(self.newest) }, row.label)
            captureDemoScreenshot(app, name: "bot-handled-list-before-\(appearance)", test: self)

            row.tap()
            let marks = app.buttons.matching(identifier: "bot-mark-handled")
            XCTAssertTrue(marks.firstMatch.appears(timeout: 10))
            XCTAssertEqual(marks.count, 2, "one Handled button per alert row")
            marks.firstMatch.tap()
            XCTAssertTrue(app.buttons["bot-undo-handled"].firstMatch.appears(timeout: 5))
            marks.firstMatch.tap()
            XCTAssertTrue(waitFor(app) { _ in marks.count == 0 }, "both alerts handled")
            captureDemoScreenshot(app, name: "bot-handled-channel-\(appearance)", test: self)

            let cleared = showList(app)
            XCTAssertTrue(waitFor(cleared) { !$0.label.contains(self.newest) && !$0.label.contains(self.older) },
                          cleared.label)
            captureDemoScreenshot(app, name: "bot-handled-list-cleared-\(appearance)", test: self)

            cleared.tap()
            let undo = app.buttons.matching(identifier: "bot-undo-handled")
            XCTAssertTrue(undo.firstMatch.appears(timeout: 10))
            undo.firstMatch.tap()
            XCTAssertTrue(waitFor(app) { _ in undo.count == 1 }, "the newest alert is unhandled again")
            let restored = showList(app)
            XCTAssertTrue(waitFor(restored) { $0.label.contains(self.newest) }, restored.label)
            captureDemoScreenshot(app, name: "bot-handled-list-restored-\(appearance)", test: self)
            app.terminate()
        }
    }

    /// iPhone: back from the channel to the Sessions list; returns the bot channel's row.
    private func showList(_ app: XCUIApplication) -> XCUIElement {
        let row = app.descendants(matching: .any)["activity-session-sess-bot"].firstMatch
        if !row.appears(timeout: 2) { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(row.appears(timeout: 10))
        // The bot sits under Idle; bring it above the tab bar so the captures show its caption.
        for _ in 0..<3 where row.frame.maxY > app.frame.maxY - 140 { app.swipeUp() }
        return row
    }

    private func waitFor(_ element: XCUIElement, timeout: TimeInterval = 5,
                         _ condition: @escaping (XCUIElement) -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in condition(element) }
        return XCTWaiter.wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: timeout) == .completed
    }
}
