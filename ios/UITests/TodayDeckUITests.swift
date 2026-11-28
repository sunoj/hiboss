// Measures the Today deck and coverage states on iPhone and the folded Duo.
// Dependencies: XCTest and the configured Today demo launch.

import XCTest

@MainActor
final class TodayDeckUITests: XCTestCase {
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
        XCTAssertGreaterThanOrEqual(details.frame.height, 44)

        let watching = app.descendants(matching: .any)["today-watching"].firstMatch
        XCTAssertTrue(watching.appears(timeout: 10))
        let tiles = watching.buttons.allElementsBoundByIndex.filter { $0.identifier != "today-watching-all" }
        XCTAssertEqual(tiles.count, 2)
        XCTAssertGreaterThanOrEqual(watching.buttons["today-watching-all"].frame.height, 44)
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

    func testCheckingUsesTicketHeightAndAllClearSharesItsTop() {
        let app = launch(["HIBOSS_DEMO_EMPTY": "1", "HIBOSS_DEMO_PANELS_DELAY_MS": "15000"])
        let checking = app.descendants(matching: .any)["today-checking"].firstMatch
        XCTAssertTrue(checking.appears(timeout: 8))
        let before = checking.frame
        evidence(app, "today-checking", [checking])
        let clear = app.descendants(matching: .any)["today-all-clear"].firstMatch
        XCTAssertTrue(clear.appears(timeout: 20))
        XCTAssertEqual(before.minY, clear.frame.minY, accuracy: 1)
        XCTAssertEqual(before.height, 280, accuracy: 1)
        XCTAssertEqual(clear.frame.height, 84, accuracy: 1)
        evidence(app, "today-all-clear", [clear])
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
