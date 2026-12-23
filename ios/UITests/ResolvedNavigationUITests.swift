// UI coverage for Home attention states and handled-decision navigation.
// Exports: HomeAttentionUITests, ResolvedNavigationUITests.
// Dependencies: XCTest.

import XCTest

/// Regression: an `isPresented`-based `navigationDestination` on the Inbox swallowed every
/// later value push, so tapping a row inside Resolved re-opened Resolved instead of the
/// message it names. Every existing test passed while that was true, because none of them
/// entered the screen and then tapped a row — the first thing a real reader does.
final class ResolvedNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_RESOLVED": "1"])
        app.launchConfiguredDemo()
    }

    func testTappingAResolvedRowLeavesTheResolvedScreen() {
        let resolvedBar = app.navigationBars["Resolved"]
        XCTAssertTrue(resolvedBar.appears(timeout: 10), "demo route should open Resolved")

        let row = app.buttons.containing(.staticText, identifier: "Ship").firstMatch
        let target = row.exists ? row : app.cells.firstMatch
        XCTAssertTrue(target.appears(timeout: 8), "Resolved should list handled decisions")
        target.tap()

        // The bug reproduced as "still on Resolved". Assert we left it, rather than
        // asserting a specific destination title — the point is not re-entering itself.
        XCTAssertTrue(
            resolvedBar.disappears(timeout: 8),
            "tapping a handled decision must not re-open Resolved"
        )
    }
}

final class HomeAttentionUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.configureDemoLaunch()
        app.launchConfiguredDemo()
    }

    func testPopulatedDemoShowsAttentionCount() {
        XCTAssertTrue(app.staticTexts["4 need you"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["1 working"].exists, "waiting sessions are not counted twice")
        XCTAssertFalse(app.buttons["today-working-sess-deploy"].exists)
        let title = app.navigationBars["Today"].staticTexts["Today"]
        XCTAssertLessThan(title.frame.midY, app.staticTexts["4 need you"].frame.minY)
        XCTAssertEqual(title.frame.midY, app.buttons["today-settings"].frame.midY, accuracy: 8)
    }

    func testTwoChoiceDecisionCanBeAnsweredInline() {
        XCTAssertTrue(app.staticTexts["4 need you"].appears(timeout: 10))
        let choice = app.buttons["Coarse grid"]
        XCTAssertTrue(choice.appears(timeout: 5))
        let alternative = app.buttons["Fine grid"]
        XCTAssertEqual(choice.frame.midY, alternative.frame.midY, accuracy: 1)
        XCTAssertEqual(choice.frame.width, alternative.frame.width, accuracy: 1)
        XCTAssertLessThanOrEqual(choice.frame.maxX, alternative.frame.minX)
        XCTAssertTrue(choice.label.contains("Larger blocks emphasize each announcement."))
        XCTAssertTrue(alternative.label.contains("Smaller tiles fit more announcements at once."))
        XCTAssertGreaterThanOrEqual(choice.frame.height, 44)
        XCTAssertGreaterThanOrEqual(alternative.frame.height, 44)
        choice.tap()
        XCTAssertTrue(app.staticTexts["3 need you"].appears(timeout: 5))
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
    }

    func testTextAskOpensDetailAndReplyRemovesItFromHome() {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_TEXT_ASK": "1"])
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["1 need you"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["1 working"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
        app.buttons["home-message-demo-text-ask"].tap()
        let reply = app.descendants(matching: .any)["message-reply-draft"].firstMatch
        XCTAssertTrue(reply.appears(timeout: 5))
        reply.tap()
        reply.typeText("Use staging")
        app.buttons["Send"].tap()
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts["Nothing needs you"].appears(timeout: 5))
    }

    func testManyOptionsRemainReachableAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["4 need you"].appears(timeout: 10))
        let tabBar = app.tabBars.firstMatch
        for id in ["c5", "c1"] {
            let ticket = app.buttons["home-message-\(id)"]
            XCTAssertTrue(ticket.appears(timeout: 5))
            for _ in 0..<5 where ticket.frame.midY >= tabBar.frame.minY { app.swipeUp() }
            XCTAssertTrue(ticket.isHittable)
            XCTAssertLessThan(ticket.frame.midY, tabBar.frame.minY)
            ticket.swipeLeft()
        }
        let option = app.buttons["Fail over to the backup gateway"]
        for _ in 0..<12 where !option.isHittable { app.swipeUp() }
        // `isHittable` already holds for a sliver above the floating tab bar, and XCTest then
        // taps that sliver's corner, outside the capsule: drag the option fully clear of the
        // bar in short steps that end held, so no momentum is left when it is tapped.
        for _ in 0..<6 where option.frame.maxY > tabBar.frame.minY {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                withVelocity: .slow, thenHoldForDuration: 0.2
            )
        }
        XCTAssertTrue(option.isHittable)
        XCTAssertLessThanOrEqual(option.frame.maxY, tabBar.frame.minY,
                                 "the tap must reach the option, not the tab bar")
        option.tap()
        XCTAssertTrue(option.disappears(timeout: 5), "the answered decision leaves Home")
        for _ in 0..<12 where !app.staticTexts["3 need you"].isHittable { app.swipeDown() }
        XCTAssertTrue(app.staticTexts["3 need you"].exists)
    }

    func testEmptyDemoShowsSettledAnswer() {
        app.terminate()
        app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_EMPTY": "1"])
        app.launchConfiguredDemo()

        XCTAssertTrue(app.staticTexts["Nothing needs you"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["3 working"].exists, "all-clear can coexist with working sessions")
        XCTAssertFalse(app.staticTexts["0 need you"].exists)
        XCTAssertFalse(app.buttons["home-message-c5"].exists)
    }

    func testZeroCountChipsStayHiddenWhileCoverageLoads() {
        app.terminate()
        app.configureDemoLaunch(["HIBOSS_DEMO_HISTORY_DELAY_MS": "60000",
                                 "HIBOSS_DEMO_REQUESTS_DELAY_MS": "60000"])
        app.launchConfiguredDemo()
        XCTAssertTrue(app.descendants(matching: .any)["today-checking"].firstMatch.appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["Checking for questions…"].exists, "the card holds the decision slot")
        XCTAssertFalse(app.staticTexts["0 need you"].exists)
        XCTAssertFalse(app.staticTexts["0 working"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
    }
}
