// Measures the first open session decision before any scrolling on Duo and iPhone.
// Dependencies: XCTest and the demo session launch and screenshot helpers.

import XCTest

@MainActor
final class DecisionTicketUITests: XCTestCase {
    func testOpenDecisionFitsAboveComposer() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1"])
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", "Dark"]
        app.launchConfiguredDemo()

        let window = app.windows.firstMatch.frame
        let folded = window.size == CGSize(width: 466, height: 678)
        let device = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        if device == "iPhone19,4" { XCTAssertTrue(folded, "Duo must be folded, got \(window)") }

        let question = app.staticTexts["decision-ticket-question"]
        let ticket = app.descendants(matching: .any)["transcript-decision-c5"]
        let options = ["Coarse grid", "Fine grid", "Keep the existing grid"].map { ticket.buttons[$0] }
        let composer = app.descendants(matching: .any)["session-reply-composer"]
        XCTAssertTrue(question.appears(timeout: 15))
        XCTAssertTrue(composer.appears(timeout: 10))
        let summary = "window \(window), question \(question.frame), last option \(options[2].frame), "
            + "composer top \(composer.frame.minY)"
        let measured = XCTAttachment(string: summary)
        measured.name = "decision-ticket-frames"
        measured.lifetime = .keepAlways
        add(measured)
        captureDemoScreenshot(app, name: "decision-ticket-\(folded ? "duo-folded" : "iphone-17")", test: self)

        // The text field exposes its glyph bounds. Measure the enclosing composer line.
        XCTAssertEqual(composer.frame.height, 48, accuracy: 1)
        for element in [question] + options {
            XCTAssertTrue(element.exists)
            XCTAssertTrue(window.contains(element.frame), summary)
            XCTAssertLessThanOrEqual(element.frame.maxY, composer.frame.minY, summary)
            XCTAssertTrue(element.isHittable, summary)
        }
        XCTAssertEqual(options[0].frame.height, options[2].frame.height, accuracy: 1)
        XCTAssertEqual(options[1].frame.height, options[2].frame.height, accuracy: 1)
        XCTAssertFalse(app.staticTexts["Conversation"].exists)
        XCTAssertFalse(app.staticTexts["Recent peers"].exists)
        XCTAssertFalse(app.staticTexts["Mac mini"].exists)
        assertTabsVisible(app, in: window, folded: folded)

        app.buttons["session-title"].tap()
        XCTAssertTrue(app.staticTexts["Mac mini"].appears(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Mac mini")).count, 1)
        XCTAssertTrue(app.buttons["Message history"].isHittable)
    }

    private func assertTabsVisible(_ app: XCUIApplication, in window: CGRect, folded: Bool) {
        if folded {
            // The Duo exposes individual rail tabs rather than a UITabBar accessibility element.
            for title in ["Box", "Progress"] {
                let tab = app.buttons[title]
                XCTAssertTrue(tab.isHittable, "The \(title) rail tab is visible")
                XCTAssertGreaterThan(tab.frame.midX, window.maxX - 96)
            }
        } else {
            XCTAssertTrue(app.tabBars.buttons["Box"].isHittable)
            XCTAssertTrue(app.tabBars.buttons["Progress"].isHittable)
        }
    }
}
