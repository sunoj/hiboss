// On the folded Duo every tab's content stays left of the side rail, also after leaving and
// returning to a tab, pushing and popping, and a trip to the background.
// Exports DuoRailInsetUITests (skipped off the folded Duo). The fold itself is covered by
// ColumnInsetCorrectorTests: no simulator unfolds a Duo.
// Dependencies: XCTest and DemoLaunchSupport with the demo sessions, Box and Progress fixtures.

import XCTest

@MainActor
final class DuoRailInsetUITests: XCTestCase {
    private static let foldedDuo = CGSize(width: 466, height: 678)
    private static let tabs = ["Today", "Sessions", "Box", "Progress"]

    override func setUpWithError() throws { continueAfterFailure = false }

    func testSessionsRowsStayLeftOfTheRail() throws {
        let app = try launch(tab: "sessions")
        assertLeftOfRail(app, prefix: "activity-session-", name: "duo-rail-sessions")
    }

    func testTodayCardsStayLeftOfTheRail() throws {
        let app = try launch(tab: nil)
        assertLeftOfRail(app, prefix: "home-message-", name: "duo-rail-today")
    }

    func testBoxItemsStayLeftOfTheRail() throws {
        let app = try launch(tab: "box", ["HIBOSS_DEMO_BOX_V2": "1"])
        assertLeftOfRail(app, prefix: "box-item-", name: "duo-rail-box")
    }

    func testProgressPostsStayLeftOfTheRail() throws {
        let app = try launch(tab: "progress")
        assertLeftOfRail(app, prefix: "progress-open-pp-", name: "duo-rail-progress")
    }

    /// Every way the folded simulator can re-lay out a tab: switch away and back, push and pop a
    /// session, background and foreground.
    func testSessionsKeepTheRailInsetAcrossTransitions() throws {
        let app = try launch(tab: "sessions")
        assertLeftOfRail(app, prefix: "activity-session-", name: nil)
        for tab in Self.tabs { tabButton(app, tab).tap() }
        tabButton(app, "Sessions").tap()
        assertLeftOfRail(app, prefix: "activity-session-", name: nil)
        rows(app, "activity-session-").firstMatch.tap()
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
            .firstMatch
        XCTAssertTrue(back.appears(timeout: 5))
        back.tap()
        assertLeftOfRail(app, prefix: "activity-session-", name: nil)
        XCUIDevice.shared.press(.home)
        app.activate()
        assertLeftOfRail(app, prefix: "activity-session-", name: "duo-rail-sessions-after-transitions")
    }

    private func launch(tab: String?, _ extra: [String: String] = [:]) throws -> XCUIApplication {
        let app = XCUIApplication()
        var environment = extra
        if let tab { environment["HIBOSS_TAB"] = tab }
        app.configureDemoLaunch(environment)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        try XCTSkipUnless(app.frame.size == Self.foldedDuo, "needs the folded Duo's side rail")
        return app
    }

    private func tabButton(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.tabBars.buttons[label].exists ? app.tabBars.buttons[label] : app.buttons[label].firstMatch
    }

    private func rows(_ app: XCUIApplication, _ prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    /// The rail's leading edge is the leftmost of its tab buttons.
    private func railMinX(_ app: XCUIApplication) -> CGFloat {
        let frames = Self.tabs.map { tabButton(app, $0).frame }
        XCTAssertTrue(frames.allSatisfy { $0.midX > app.frame.width - 84 }, "\(frames)")
        return frames.map(\.minX).min() ?? app.frame.maxX
    }

    /// Every visible row ends left of the rail; a row running under it is the overflow.
    private func assertLeftOfRail(_ app: XCUIApplication, prefix: String, name: String?) {
        let first = rows(app, prefix).firstMatch
        XCTAssertTrue(first.appears(timeout: 10), prefix)
        let rail = railMinX(app)
        let visible = rows(app, prefix).allElementsBoundByIndex.map(\.frame)
            .filter { !$0.isEmpty && $0.minY < app.frame.maxY && $0.maxY > 0 }
        XCTAssertFalse(visible.isEmpty, prefix)
        let trailing = visible.map(\.maxX).max() ?? 0
        if let name { captureDemoScreenshot(app, name: name, test: self) }
        XCTAssertLessThanOrEqual(trailing, rail, "\(prefix) rows end at \(trailing), the rail starts at \(rail)")
    }
}
