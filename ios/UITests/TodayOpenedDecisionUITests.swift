// A decision opened from the Today deck stays on screen after it is answered there, while the
// deck underneath settles the answered card and advances to the next one.
// Exports TodayOpenedDecisionUITests. Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class TodayOpenedDecisionUITests: XCTestCase {
    /// The boss answers on the card, then opens it while "Reply sent." still shows. The deck then
    /// advances underneath; the opened decision must stay the one that was opened.
    func testDecisionOpenedAfterAnsweringStaysWhileTheDeckAdvances() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_STABLE_DEADLINES": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let card = app.buttons["home-message-c5"]
        XCTAssertTrue(card.appears(timeout: 10))
        let asked = card.label
        app.buttons["Coarse grid"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["today-ticket-resolved"].firstMatch.appears(timeout: 3))
        card.tap()
        let question = app.staticTexts["message-question"]
        XCTAssertTrue(question.appears(timeout: 3), "the answered decision opens")
        // The deck lingers on its settled card, then advances to the next decision.
        Thread.sleep(forTimeInterval: 4)
        captureDemoScreenshot(app, name: "today-opened-after-answer", test: self)
        XCTAssertTrue(question.exists, "The opened decision went blank after the deck advanced")
        XCTAssertEqual(question.label, asked, "The opened decision switched to another one")
    }

    /// Every message Today can open reaches its session, and Back returns the way it came.
    func testDeliveredMessageOpensItsSession() {
        assertOpensSession(from: "today-delivered-h2", session: "payments")
    }

    func testDecisionOpensItsSession() {
        assertOpensSession(from: "home-message-c5", session: "release")
    }

    private func assertOpensSession(from row: String, session: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.configureDemoLaunch()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let entry = app.buttons[row].firstMatch
        for _ in 0..<8 where !(entry.exists && entry.isHittable) { app.swipeUp() }
        XCTAssertTrue(entry.appears(timeout: 5), row)
        entry.tap()
        let question = app.staticTexts["message-question"]
        XCTAssertTrue(question.appears(timeout: 5), "the message opens")
        let asked = question.label
        let open = app.buttons["Open session"]
        for round in 1...2 {
            for _ in 0..<8 where !(open.exists && open.isHittable) { app.swipeUp() }
            open.tap()
            let title = app.buttons["session-title"]
            XCTAssertTrue(title.appears(timeout: 8), "round \(round): Open session shows the thread")
            XCTAssertTrue(title.label.localizedCaseInsensitiveContains(session), title.label)
            XCTAssertFalse(app.tabBars.firstMatch.isHittable, "a phone thread hides the tabs")
            captureDemoScreenshot(app, name: "\(row)-session-\(round)", test: self)
            app.navigationBars.buttons["BackButton"].tap()
            XCTAssertTrue(question.appears(timeout: 5), "Back returns to the message")
            XCTAssertEqual(question.label, asked)
            XCTAssertTrue(app.tabBars.buttons["Today"].appears(timeout: 5), "the message keeps the tabs")
        }
        app.navigationBars.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["today-settings"].appears(timeout: 5), "one more Back returns to Today")
    }
}
