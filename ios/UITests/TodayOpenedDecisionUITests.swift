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
}
