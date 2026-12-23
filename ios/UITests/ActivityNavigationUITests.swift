// Covers the merged history browser, direct Home session links and offline empty states.
// Exports: ActivityNavigationUITests with screenshots of each changed interaction.
// Dependencies: XCTest and DemoLaunchSupport.

import XCTest

final class ActivityNavigationUITests: AppUITestCase {

    private func launch(_ extra: [String: String] = [:]) {
        app.configureDemoLaunch(extra)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
    }

    @MainActor
    func testEveryTabShowsOneLiveConnectionIndicator() {
        launch()
        let live = app.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Connection: Live"))
        for tab in ["Today", "Sessions", "Box", "Progress"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(live.firstMatch.appears(timeout: 5), tab)
            XCTAssertEqual(live.count, 1, tab)
        }
    }

    func testSessionWaitingOnTheBossShowsItsQuestion() {
        launch()
        app.tabBars.buttons["Sessions"].tap()
        let row = app.buttons["activity-session-sess-deploy"]
        XCTAssertTrue(row.appears(timeout: 8))
        XCTAssertTrue(row.label.contains("Which release banner grid should ship"), row.label)
    }

    func testPinnedSessionSurvivesRelaunchAndReturnsToItsGroup() {
        launch()
        app.tabBars.buttons["Sessions"].tap()
        let row = app.buttons["activity-session-sess-deploy"]
        XCTAssertTrue(row.appears(timeout: 8))
        row.press(forDuration: 1)
        app.buttons["Pin session"].tap()
        let pinned = app.staticTexts["Pinned"]
        XCTAssertTrue(pinned.appears(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: row.identifier).count, 1)
        screenshot("pinned-session")
        app.terminate()
        app.launchConfiguredDemo()
        app.tabBars.buttons["Sessions"].tap()
        XCTAssertTrue(pinned.appears(timeout: 5))
        XCTAssertLessThan(row.frame.minY, app.staticTexts["Needs you"].frame.minY)
        row.press(forDuration: 1)
        app.buttons["Unpin session"].tap()
        XCTAssertTrue(pinned.disappears(timeout: 5))
        XCTAssertTrue(row.isHittable)
    }

    func testActivityCombinesSessionsAndMessagesAndRemembersSelection() {
        launch()
        XCTAssertTrue(app.tabBars.buttons["Sessions"].appears(timeout: 10))
        XCTAssertEqual(app.tabBars.buttons.count, 4)
        app.tabBars.buttons["Sessions"].tap()
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 5))
        screenshot("activity-sessions")
        app.buttons["activity-session-sess-deploy"].tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5))
        screenshot("activity-transcript")
        app.navigationBars.buttons.firstMatch.tap()
        app.openAllMessages()
        XCTAssertTrue(app.cells.firstMatch.appears(timeout: 5))
        screenshot("activity-messages")
        app.tabBars.buttons["Today"].tap()
        app.tabBars.buttons["Sessions"].tap()
        XCTAssertTrue(app.segmentedControls["history-segments"].exists, "the tab keeps its history and segments")
    }

    func testHomeSessionMenuOpensTranscriptWithoutOpeningDetail() {
        launch()
        let row = app.buttons["home-message-c5"]
        XCTAssertTrue(row.appears(timeout: 10))
        row.press(forDuration: 1)
        let session = app.buttons["home-session-c5"]
        XCTAssertTrue(session.appears(timeout: 10))
        session.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 5))
        XCTAssertFalse(app.staticTexts["message-question"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "the thread takes the tabs' space")
        screenshot("home-direct-transcript")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].appears(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
        XCTAssertTrue(row.appears(timeout: 5))
    }

    func testUnhealthyEmptyHomeNeverClaimsAllClear() {
        for state in ["failed", "connecting", "disconnected"] {
            launch(["HIBOSS_DEMO_EMPTY": "1", "HIBOSS_DEMO_CONNECTION": state])
            let status = app.staticTexts["home-connection-status"]
            XCTAssertTrue(status.appears(timeout: 10), state)
            XCTAssertFalse(app.staticTexts["Nothing needs you"].exists, state)
            screenshot("empty-\(state)")
            app.terminate()
        }
    }

    private func screenshot(_ name: String) {
        retainScreenshot(app.screenshot(), named: (ProcessInfo.processInfo.environment["UX_TOUR_PREFIX"] ?? "") + name)
    }
}
