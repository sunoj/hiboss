// The session's own cards in configured demo mode (HIBOSS_DEMO_SESSION_CARDS): a strip pinned
// under the navigation bar above the transcript, nothing at all for a session without cards, a
// band height that never changes while paging, Answer opening the form, Earlier listing the
// finished cards, and the 320 pt trailing column on a wide iPad with the session facts below the
// cards (no column for a session without cards). Captures light and dark shots.
// Exports SessionCardsUITests. Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class SessionCardsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String: String] = ["HIBOSS_DEMO_SESSION": "1"],
                        appearance: String = "Light") -> XCUIApplication {
        let app = XCUIApplication()
        var environment = extra
        environment["HIBOSS_DEMO_SESSION_CARDS"] = "1"
        app.configureDemoLaunch(environment)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func skipOnPad() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "the strip test runs on iPhone")
    }

    func testHomeScreenWidgetLinkOpensTheSelectedCard() throws {
        let app = launch(["HIBOSS_TAB": "sessions"])
        XCTAssertTrue(app.buttons["activity-session-sess-deploy"].appears(timeout: 15))
        app.open(try XCTUnwrap(URL(string: "hiboss://panel?id=demo-cards-checklist")))
        XCTAssertTrue(app.navigationBars["Release checklist"].appears(timeout: 15))
    }

    func testStripSitsUnderTheNavigationBarAboveTheTranscript() throws {
        try skipOnPad()
        for appearance in ["Light", "Dark"] {
            let app = launch(appearance: appearance)
            let strip = element(app, "session-cards-strip")
            XCTAssertTrue(strip.appears(timeout: 15))
            XCTAssertTrue(element(app, "session-card-demo-cards-checklist").isHittable)
            XCTAssertTrue(app.buttons["Earlier (3)"].exists)
            XCTAssertFalse(element(app, "session-cards-column").exists)
            let bar = app.navigationBars.firstMatch.frame
            let transcript = element(app, "session-transcript")
            XCTAssertTrue(transcript.appears(timeout: 10))
            // The container's frame starts at its header text, inside the band's 8 pt top padding.
            XCTAssertEqual(strip.frame.minY, bar.maxY, accuracy: 14, "pinned under the navigation bar")
            XCTAssertGreaterThanOrEqual(transcript.frame.minY, strip.frame.maxY - 1, "above the transcript")
            captureDemoScreenshot(app, name: "session-cards-iphone-\(appearance)", test: self)
            app.terminate()
        }
    }

    func testSessionWithoutCardsShowsNothing() throws {
        try skipOnPad()
        let app = launch(["HIBOSS_TAB": "sessions"])
        let payments = app.buttons["activity-session-sess-pay"]
        XCTAssertTrue(payments.appears(timeout: 15))
        payments.tap()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 10))
        XCTAssertTrue(element(app, "session-reply-composer").appears(timeout: 10))
        XCTAssertFalse(element(app, "session-cards-strip").exists)
        XCTAssertFalse(element(app, "session-cards-column").exists)
        XCTAssertFalse(app.staticTexts["Live cards"].exists)
        captureDemoScreenshot(app, name: "session-cards-iphone-none", test: self)
    }

    func testStripHeightStaysTheSameAcrossPages() throws {
        try skipOnPad()
        let app = launch()
        let strip = element(app, "session-cards-strip")
        XCTAssertTrue(strip.appears(timeout: 15))
        let transcript = element(app, "session-transcript")
        XCTAssertTrue(transcript.appears(timeout: 10))
        let band = strip.frame, top = transcript.frame.minY
        for next in ["demo-cards-tests", "demo-cards-monitor"] {
            strip.swipeLeft()
            let card = element(app, "session-card-\(next)")
            XCTAssertTrue(card.waitUntil(timeout: 5) { $0.frame.minX < band.midX }, "paged to \(next)")
            XCTAssertEqual(strip.frame, band, "the band never changes size")
            XCTAssertEqual(transcript.frame.minY, top, accuracy: 0.5, "the transcript never moves")
        }
    }

    func testAnswerOpensTheQuestionnaireForm() throws {
        try skipOnPad()
        let app = launch()
        XCTAssertTrue(element(app, "session-cards-strip").appears(timeout: 15))
        let needsYou = app.buttons.matching(NSPredicate(format: "label CONTAINS 'needs you'")).firstMatch
        XCTAssertTrue(needsYou.exists)
        needsYou.tap()
        let card = element(app, "session-card-demo-cards-tests")
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(card.waitUntil(timeout: 5) { $0.frame.minX >= screen.minX && $0.frame.maxX <= screen.maxX },
                      "paged so the card is fully on screen")
        XCTAssertTrue(card.label.contains("Checkout journey tests"))
        // The face is one accessibility element (Answer is its custom action): tap the Answer… button.
        card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.frame.width - 45, dy: 42)).tap()
        XCTAssertTrue(element(app, "session-card-detail").appears(timeout: 10))
        XCTAssertTrue(app.buttons["Send answer"].appears(timeout: 10))
        XCTAssertTrue(app.buttons["Send answer"].isHittable, "the detail scrolls to the form")
        captureDemoScreenshot(app, name: "session-cards-iphone-answer", test: self)
    }

    func testEarlierListsTheFinishedCardsAndOpensOne() throws {
        try skipOnPad()
        let app = launch()
        let earlier = app.buttons["Earlier (3)"]
        XCTAssertTrue(earlier.appears(timeout: 15))
        earlier.tap()
        XCTAssertTrue(element(app, "session-cards-earlier").appears(timeout: 5))
        let bench = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Image pipeline benchmark'")).firstMatch
        XCTAssertTrue(bench.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Staging smoke tests'")).firstMatch.exists)
        captureDemoScreenshot(app, name: "session-cards-iphone-earlier", test: self)
        bench.tap()
        XCTAssertTrue(element(app, "session-card-detail").appears(timeout: 10))
        XCTAssertTrue(app.navigationBars["Image pipeline benchmark"].exists)
    }

    func testWideIPadShowsTheCardsInATrailingColumn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the column needs a wide detail pane")
        XCUIDevice.shared.orientation = .landscapeLeft
        for appearance in ["Light", "Dark"] {
            let app = launch(["HIBOSS_TAB": "sessions"], appearance: appearance)
            let deploy = app.buttons["activity-session-sess-deploy"]
            XCTAssertTrue(deploy.appears(timeout: 15))
            deploy.tap()
            let column = element(app, "session-cards-column")
            XCTAssertTrue(column.appears(timeout: 10))
            XCTAssertEqual(column.frame.width, 320, accuracy: 1)
            XCTAssertFalse(element(app, "session-cards-strip").exists)
            XCTAssertTrue(element(app, "session-card-demo-cards-checklist").isHittable)
            attachScreen("session-cards-ipad-\(appearance)")
            assertFactsBelowTheCards(app, column: column)
            attachScreen("session-cards-ipad-facts-\(appearance)")
            app.terminate()
        }
    }

    /// Wide iPad: a session without cards gets no column at all, so no facts column either.
    func testWideIPadSessionWithoutCardsHasNoColumn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the column needs a wide detail pane")
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch(["HIBOSS_TAB": "sessions"])
        let payments = app.buttons["activity-session-sess-pay"]
        XCTAssertTrue(payments.appears(timeout: 15))
        payments.tap()
        XCTAssertTrue(element(app, "session-reply-composer").appears(timeout: 10))
        attachScreen("session-cards-ipad-none")
        XCTAssertTrue(element(app, "session-cards-column").disappears(timeout: 5), "no column")
        XCTAssertFalse(element(app, "session-cards-column-facts").exists)
        XCTAssertFalse(element(app, "session-cards-strip").exists)
    }

    /// The column's session facts (agent, machine, branch, started) sit below the last card.
    private func assertFactsBelowTheCards(_ app: XCUIApplication, column: XCUIElement) {
        let facts = element(app, "session-cards-column-facts")
        XCTAssertTrue(facts.appears(timeout: 10), "the column holds the session facts")
        for _ in 0..<4 where !facts.isHittable { column.swipeUp() }
        XCTAssertTrue(facts.isHittable)
        for label in ["Agent", "Machine", "Branch", "Started"] {
            XCTAssertTrue(facts.staticTexts[label].exists, label)
        }
        XCTAssertTrue(facts.staticTexts["worker-deploy"].exists)
        XCTAssertTrue(facts.staticTexts["Mac mini"].exists)
        XCTAssertTrue(facts.staticTexts["release/v2.4"].exists)
        let cards = column.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'session-card-demo-'")).allElementsBoundByIndex
        let lastCard = cards.map(\.frame.maxY).max() ?? 0
        XCTAssertGreaterThan(facts.frame.minY, lastCard, "below the cards")
        XCTAssertGreaterThanOrEqual(facts.frame.minX, column.frame.minX)
        XCTAssertLessThanOrEqual(facts.frame.maxX, column.frame.maxX)
    }

    private func attachScreen(_ name: String) {
        retainScreenshot(XCUIScreen.main.screenshot(), named: name)
    }
}

private extension XCUIElement {
    /// Polls every 0.1 s until the element exists and meets the condition.
    func waitUntil(timeout: TimeInterval, _ condition: (XCUIElement) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !(exists && condition(self)) {
            if Date() >= deadline { return false }
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.1)))
        }
        return true
    }
}
