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

    func testExpandingDecisionChangesIdleCustomAnswerTarget() {
        let app = launchSession()
        let field = app.textFields["session-reply-draft"]
        XCTAssertTrue(field.appears(timeout: 10))
        XCTAssertTrue(field.placeholderValue?.contains("Which release banner grid") == true)
        let collapsed = app.buttons["needs-row-c1"]
        XCTAssertTrue(collapsed.appears(timeout: 5))
        app.expandPinnedDecision("c1")
        XCTAssertTrue(field.placeholderValue?.contains("Production deploy will DROP") == true)
    }

    func testCachedConversationShowsWhileEventsAreLoading() {
        let app = launchSession(["HIBOSS_DEMO_EMPTY": "1", "HIBOSS_DEMO_THREADS": "1",
                                 "HIBOSS_DEMO_TRANSCRIPT_DELAY_MS": "60000",
                                 "HIBOSS_DEMO_TRANSCRIPT_EMPTY_FAILURE": "1"])
        XCTAssertTrue(app.staticTexts["Use the smaller release batch?"].appears(timeout: 10))
    }

    func testDeadlineAndDefaultChangeTogetherWhileTicketStaysOpen() {
        let app = launchSession(["HIBOSS_DEMO_GRID_DEADLINE_SECONDS": "12"])
        let ticket = app.descendants(matching: .any)["transcript-decision-c5"]
        let deadline = ticket.staticTexts["decision-deadline"]
        let consequence = app.staticTexts["decision-timing-c5"]
        XCTAssertTrue(consequence.appears(timeout: 8))
        XCTAssertTrue(consequence.label.hasPrefix("If no answer by"))
        let expired = NSPredicate(format: "label == %@", "Expired")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: expired, evaluatedWith: deadline)],
                                      timeout: 20), .completed)
        XCTAssertFalse(ticket.staticTexts["left"].exists)
        XCTAssertFalse(ticket.buttons["Coarse grid"].isEnabled)
        // No outcome is claimed before the server confirms one (another device may have answered).
        XCTAssertTrue(consequence.label.hasPrefix("Expired at"), consequence.label)
        XCTAssertTrue(consequence.label.contains("The default was A, “Coarse grid”."), consequence.label)
        XCTAssertFalse(consequence.label.contains("took"), consequence.label)
    }

    func testRouteTakeoverClosesTicketDetails() {
        assertRouteTakeoverClosesSheet(closeLabel: "Hide details") { $0.buttons["Details"].firstMatch.tap() }
    }

    func testRouteTakeoverClosesSessionDetails() {
        assertRouteTakeoverClosesSheet { $0.openSessionDetails() }
    }

    private func assertRouteTakeoverClosesSheet(closeLabel: String = "Close", _ open: (XCUIApplication) -> Void) {
        let app = launchSession(["HIBOSS_DEMO_SESSION_TAKEOVER_DELAY_MS": "12000"])
        XCTAssertTrue(app.staticTexts["decision-ticket-question"].appears(timeout: 8))
        open(app)
        let done = app.buttons[closeLabel]
        XCTAssertTrue(done.appears(timeout: 5))
        XCTAssertTrue(done.disappears(timeout: 17), "The router must dismiss the open sheet")
        let title = app.buttons["session-title"]
        let hittable = NSPredicate(format: "isHittable == true")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: hittable, evaluatedWith: title)],
                                      timeout: 5), .completed)
    }

    private func launchSession(_ extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_SESSION": "1"].merging(extra) { $1 })
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        return app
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
