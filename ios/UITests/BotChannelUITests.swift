// The bot-channel screen for integration sessions in configured demo mode: chart card, filter,
// folded repeats, address chips, the notify bar (and its revert on failure), no composer, and a
// plain alerting bot with no fill UI at all. Captures light, dark and landscape screenshots.
// Exports BotChannelUITests. Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class BotChannelUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ variant: String, appearance: String = "Light",
                        extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        var environment = extra
        environment["HIBOSS_DEMO_BOT"] = variant
        app.configureDemoLaunch(environment)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.descendants(matching: .any)["bot-channel"].firstMatch.appears(timeout: 15))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testTradingChannelShowsChartFilterRepeatsAndNoComposer() {
        for appearance in ["Light", "Dark"] {
            let app = launch("trading", appearance: appearance)
            XCTAssertTrue(element(app, "fill-chart-card").appears(timeout: 10))
            XCTAssertTrue(element(app, "bot-filter").exists)
            XCTAssertTrue(element(app, "bot-event-repeat").exists, "three Arbitrum gas warnings fold into ×3")
            XCTAssertTrue(element(app, "bot-fills-group").exists)
            XCTAssertTrue(element(app, "bot-channel-bar").exists)
            XCTAssertFalse(element(app, "session-reply-composer").exists)
            XCTAssertFalse(app.textFields["session-note-body"].exists)
            XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "bot-event-row").count, 3)
            captureDemoScreenshot(app, name: "bot-channel-\(appearance)", test: self)
            app.terminate()
        }
    }

    func testExpandingAStartedRowShowsEveryFieldAndAddressChips() {
        let app = launch("trading")
        let started = app.descendants(matching: .any).matching(identifier: "bot-event-row")
            .matching(NSPredicate(format: "label CONTAINS 'started'")).element(boundBy: 0)
        for _ in 0..<8 where !started.isHittable { app.swipeUp() }
        XCTAssertTrue(started.isHittable)
        let heightBefore = started.frame.height
        started.tap()
        XCTAssertTrue(element(app, "bot-address-chip").appears(timeout: 5))
        XCTAssertGreaterThan(started.frame.height, heightBefore)
        captureDemoScreenshot(app, name: "bot-channel-expanded", test: self)
    }

    func testFilterShowsOnlyTheChosenCategory() {
        let app = launch("trading")
        let filter = element(app, "bot-filter")
        XCTAssertTrue(filter.appears(timeout: 10))
        filter.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fills'")).firstMatch.tap()
        XCTAssertTrue(element(app, "bot-fills-group").appears(timeout: 5))
        XCTAssertFalse(element(app, "bot-event-row").exists)
        filter.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All'")).firstMatch.tap()
        XCTAssertTrue(element(app, "bot-event-row").appears(timeout: 5))
    }

    func testQuietChartIsOneLineWithTheLastFill() {
        let app = launch("quiet")
        let card = element(app, "fill-chart-card")
        XCTAssertTrue(card.appears(timeout: 10))
        XCTAssertTrue(card.label.contains("No fills in 24 hours"), card.label)
        XCTAssertTrue(element(app, "bot-filter").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fills'"))
            .firstMatch.exists, "a channel that had fills keeps its Fills segment")
        captureDemoScreenshot(app, name: "bot-channel-quiet", test: self)
    }

    func testAlertingBotShowsNoFillUI() {
        for appearance in ["Light", "Dark"] {
            let app = launch("alerts", appearance: appearance)
            XCTAssertTrue(element(app, "bot-event-row").appears(timeout: 10))
            XCTAssertFalse(element(app, "fill-chart-card").exists)
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'fills'")).firstMatch.exists)
            let filter = element(app, "bot-filter")
            XCTAssertTrue(filter.exists, "alerts and status events still get a filter")
            XCTAssertFalse(filter.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fills'")).firstMatch.exists)
            XCTAssertFalse(element(app, "session-reply-composer").exists)
            captureDemoScreenshot(app, name: "bot-channel-alerts-\(appearance)", test: self)
            app.terminate()
        }
    }

    /// The list row wears the bot's avatar (trading) or the bot glyph (alerts), never a project letter.
    func testSessionListShowsTheBotMark() {
        for variant in ["trading", "alerts"] {
            let app = launch(variant)
            // iPhone: back to the list; iPad landscape already shows it beside the channel.
            let row = element(app, "activity-session-sess-bot")
            if !row.appears(timeout: 2) { app.navigationBars.buttons.element(boundBy: 0).tap() }
            XCTAssertTrue(row.appears(timeout: 10))
            XCTAssertTrue(row.label.contains(variant == "alerts" ? "uptime-watch" : "px-filler"), row.label)
            captureDemoScreenshot(app, name: "bot-session-list-\(variant)", test: self)
            app.terminate()
        }
    }

    func testNotifyMenuWritesTheLevel() {
        let app = launch("trading")
        let menu = app.buttons["bot-notify-menu"]
        XCTAssertTrue(menu.appears(timeout: 10))
        XCTAssertEqual(menu.value as? String, "Alerts only")
        menu.tap()
        app.buttons["Off"].firstMatch.tap()
        let saved = NSPredicate(format: "value == 'Off'")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: saved, evaluatedWith: menu)], timeout: 5), .completed)
        XCTAssertFalse(element(app, "bot-notify-error").exists)
    }

    func testNotifyFailureRevertsWithAnInlineError() {
        let app = launch("trading", extra: ["HIBOSS_DEMO_BOT_NOTIFY_FAILS": "1"])
        let menu = app.buttons["bot-notify-menu"]
        XCTAssertTrue(menu.appears(timeout: 10))
        menu.tap()
        app.buttons["All events"].firstMatch.tap()
        XCTAssertTrue(element(app, "bot-notify-error").appears(timeout: 5))
        XCTAssertEqual(menu.value as? String, "Alerts only")
        captureDemoScreenshot(app, name: "bot-channel-notify-error", test: self)
    }
}
