// The bot-channel screen for integration sessions in configured demo mode: record chart cards (one
// per active template, the second folded), the filter (chips past four segments, segmented up to
// four), folded repeats, address chips, the notify bar (and its revert on failure), no composer, a
// count-only template, a quiet chart, and a plain alerting bot with no chart UI at all.
// Captures light and dark screenshots. Exports BotChannelUITests. Dependencies: XCTest, DemoLaunchSupport.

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

    func testHistoryOnlyChannelDoesNotShowAReconnectBanner() {
        let app = launch("billing", extra: ["HIBOSS_DEMO_TRANSCRIPT_UNAVAILABLE": "1"])
        XCTAssertTrue(element(app, "record-chart-card").appears(timeout: 10))
        let stale = app.staticTexts["list-stale-banner"].firstMatch
        XCTAssertFalse(stale.waitForExistence(timeout: 2))
    }

    func testDeployChannelShowsTwoChartsFilterRepeatsAndNoComposer() {
        for appearance in ["Light", "Dark"] {
            let app = launch("deploy", appearance: appearance)
            let cards = app.descendants(matching: .any).matching(identifier: "record-chart-card")
            XCTAssertTrue(cards.firstMatch.appears(timeout: 10))
            XCTAssertEqual(cards.count, 2, "Deploys and Failed deploys")
            XCTAssertGreaterThan(cards.element(boundBy: 0).frame.height, cards.element(boundBy: 1).frame.height * 2,
                                 "the first card is open, the second folds to one line")
            XCTAssertTrue(element(app, "bot-filter").exists)
            XCTAssertTrue(element(app, "bot-event-repeat").exists, "three slow-rollout warnings fold into ×3")
            XCTAssertTrue(element(app, "bot-records-group").exists)
            XCTAssertTrue(element(app, "bot-channel-bar").exists)
            XCTAssertFalse(element(app, "session-reply-composer").exists)
            XCTAssertFalse(app.textFields["session-note-body"].exists)
            captureDemoScreenshot(app, name: "bot-channel-deploy-\(appearance)", test: self)
            app.terminate()
        }
    }

    func testAFoldedCardOpensOnTapAndKeepsTheOthersInPlace() {
        let app = launch("deploy")
        let cards = app.descendants(matching: .any).matching(identifier: "record-chart-card")
        XCTAssertTrue(cards.firstMatch.appears(timeout: 10))
        let folded = cards.element(boundBy: 1)
        let height = folded.frame.height
        XCTAssertTrue(folded.label.hasPrefix("Failed deploys"), folded.label)
        folded.tap()
        let opened = NSPredicate { _, _ in folded.frame.height > height * 2 }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: opened, evaluatedWith: folded)], timeout: 5), .completed)
        captureDemoScreenshot(app, name: "bot-channel-deploy-both-open", test: self)
    }

    func testARecordLineOpensToItsFullMessageAndClosesAgain() {
        let app = launch("deploy")
        let line = app.descendants(matching: .any).matching(identifier: "bot-record-line").firstMatch
        // Scroll until the line clears the notify bar: XCUI calls a line under the bar hittable.
        let bar = element(app, "bot-channel-bar")
        for _ in 0..<8 where !line.isHittable || line.frame.maxY > bar.frame.minY {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
        XCTAssertTrue(line.isHittable)
        let others = app.descendants(matching: .any).matching(identifier: "bot-record-line")
        let secondLabel = others.element(boundBy: 1).label
        line.tap()
        let details = element(app, "bot-record-details")
        XCTAssertTrue(details.appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["region"].exists, "the region field is only in the full message")
        XCTAssertEqual(others.element(boundBy: 1).label, secondLabel, "the next line is unchanged")
        captureDemoScreenshot(app, name: "bot-channel-record-line-open", test: self)
        line.tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
    }

    func testExpandingAStartedRowShowsEveryFieldAndAddressChips() {
        let app = launch("deploy")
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

    func testATemplateSegmentShowsOnlyItsCardAndRows() {
        let app = launch("deploy")
        let filter = element(app, "bot-filter")
        XCTAssertTrue(filter.appears(timeout: 10))
        filter.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deploys '")).firstMatch.tap()
        XCTAssertTrue(element(app, "bot-records-group").appears(timeout: 5))
        XCTAssertFalse(element(app, "bot-event-row").exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "record-chart-card").count, 1)
        captureDemoScreenshot(app, name: "bot-channel-deploys-filter", test: self)
        filter.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All'")).firstMatch.tap()
        XCTAssertTrue(element(app, "bot-event-row").appears(timeout: 5))
    }

    func testBillingChannelKeepsTheSegmentedControl() {
        for appearance in ["Light", "Dark"] {
            let app = launch("billing", appearance: appearance)
            XCTAssertTrue(element(app, "record-chart-card").appears(timeout: 10))
            let invoices = app.segmentedControls["bot-filter"].buttons.matching(NSPredicate(format: "label BEGINSWITH 'Invoices'"))
            XCTAssertTrue(invoices.firstMatch.exists, "four segments stay a segmented control")
            XCTAssertTrue(element(app, "bot-records-group").exists)
            captureDemoScreenshot(app, name: "bot-channel-billing-\(appearance)", test: self)
            app.terminate()
        }
    }

    func testCountOnlyTemplateShowsTheCountAndDeploysReadAsStatus() {
        let app = launch("counts")
        let card = element(app, "record-chart-card")
        XCTAssertTrue(card.appears(timeout: 10))
        XCTAssertTrue(card.label.hasPrefix("Failed deploys, last 24 hours"), card.label)
        XCTAssertFalse(card.label.contains("total"), card.label)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "bot-event-row")
            .matching(NSPredicate(format: "label CONTAINS 'Deploy finished'")).firstMatch.exists,
                      "records of a template that is not active read as status")
        captureDemoScreenshot(app, name: "bot-channel-counts", test: self)
    }

    func testQuietChartIsOneLineWithTheLastRecord() {
        let app = launch("quiet")
        let card = element(app, "record-chart-card")
        XCTAssertTrue(card.appears(timeout: 10))
        XCTAssertTrue(card.label.contains("Deploys: none in 24 hours"), card.label)
        XCTAssertTrue(element(app, "bot-filter").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deploys'"))
            .firstMatch.exists, "a template with a card keeps its segment")
        captureDemoScreenshot(app, name: "bot-channel-quiet", test: self)
    }

    func testAlertingBotShowsNoChartUI() {
        for appearance in ["Light", "Dark"] {
            let app = launch("alerts", appearance: appearance)
            XCTAssertTrue(element(app, "bot-event-row").appears(timeout: 10))
            XCTAssertFalse(element(app, "record-chart-card").exists)
            let filter = element(app, "bot-filter")
            XCTAssertTrue(filter.exists, "alerts and status events still get a filter")
            XCTAssertEqual(filter.buttons.count, 3, "All · Alerts · Status")
            XCTAssertFalse(element(app, "session-reply-composer").exists)
            captureDemoScreenshot(app, name: "bot-channel-alerts-\(appearance)", test: self)
            app.terminate()
        }
    }

    /// The list row wears the bot's avatar (deploy) or the bot glyph (alerts), never a project letter.
    func testSessionListShowsTheBotMark() {
        for variant in ["deploy", "alerts"] {
            let app = launch(variant)
            // iPhone: back to the list; iPad landscape already shows it beside the channel.
            let row = element(app, "activity-session-sess-bot")
            if !row.appears(timeout: 2) { app.navigationBars.buttons.element(boundBy: 0).tap() }
            XCTAssertTrue(row.appears(timeout: 10))
            XCTAssertTrue(row.label.contains(variant == "alerts" ? "uptime-watch" : "deploy-bot"), row.label)
            captureDemoScreenshot(app, name: "bot-session-list-\(variant)", test: self)
            app.terminate()
        }
    }

    func testNotifyMenuWritesTheLevel() {
        let app = launch("deploy")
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
        let app = launch("deploy", extra: ["HIBOSS_DEMO_BOT_NOTIFY_FAILS": "1"])
        let menu = app.buttons["bot-notify-menu"]
        XCTAssertTrue(menu.appears(timeout: 10))
        menu.tap()
        app.buttons["All events"].firstMatch.tap()
        XCTAssertTrue(element(app, "bot-notify-error").appears(timeout: 5))
        XCTAssertEqual(menu.value as? String, "Alerts only")
        captureDemoScreenshot(app, name: "bot-channel-notify-error", test: self)
    }
}
