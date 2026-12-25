// Exercises the `/` command menu of the session composer in configured demo mode.
// Exports SessionCommandsUITests, retaining light and dark screenshot evidence.
// Dependencies: XCTest and DemoLaunchSupport.

import XCTest

@MainActor
final class SessionCommandsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testTypedCommandIsSuggestedAndSent() {
        for appearance in ["Light", "Dark"] {
            let app = launch(appearance: appearance)
            let field = openNote(app)
            field.tap()
            field.typeText("/")
            XCTAssertTrue(app.buttons["session-command-return"].appears(timeout: 5))
            XCTAssertTrue(app.buttons["session-command-ai"].isHittable)
            captureDemoScreenshot(app, name: "session-commands-\(appearance)", test: self)
            field.typeText("a")
            XCTAssertFalse(app.buttons["session-command-return"].exists)
            XCTAssertFalse(app.buttons["send-session-note"].isEnabled, "a half-typed name is not a note")
            app.buttons["session-command-ai"].tap()
            XCTAssertEqual(field.value as? String, "/ai ")
            let send = app.buttons["send-session-note"]
            XCTAssertTrue(app.staticTexts["session-command-hint"].appears(timeout: 5))
            XCTAssertFalse(send.isEnabled, "a required argument is missing")
            field.typeText("translate hello")
            XCTAssertTrue(send.isEnabled)
            XCTAssertEqual(send.label, "Send command")
            send.tap()
            XCTAssertTrue(app.staticTexts["/ai translate hello"].appears(timeout: 10))
            XCTAssertEqual(field.value as? String, "Write a note…")
            captureDemoScreenshot(app, name: "session-command-sent-\(appearance)", test: self)
            app.terminate()
        }
    }

    func testMenuOffersCommandsWhileReplying() {
        let app = launch()
        app.buttons["session-composer-mode"].tap()
        let command = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '/return'")).firstMatch
        XCTAssertTrue(command.appears(timeout: 5))
        captureDemoScreenshot(app, name: "session-command-menu", test: self)
        command.tap()
        let field = app.textFields["session-note-body"]
        XCTAssertTrue(field.appears(timeout: 5))
        XCTAssertEqual(field.value as? String, "/return")
        XCTAssertTrue(app.buttons["send-session-note"].isEnabled)
    }

    func testRefusedCommandKeepsTheTextAndExplains() {
        let app = launch(["HIBOSS_DEMO_COMMAND_FAILS": "1"])
        let field = openNote(app)
        field.tap()
        field.typeText("/return")
        app.buttons["send-session-note"].tap()
        XCTAssertTrue(app.staticTexts["This session no longer offers this command."].appears(timeout: 10))
        XCTAssertEqual(field.value as? String, "/return")
        XCTAssertFalse(app.buttons["send-session-note"].isEnabled, "a refused command is not sent as a note")
    }

    func testSessionWithoutCommandsSendsTheTextAsANote() {
        let app = launch(["HIBOSS_DEMO_COMMANDS": "0"])
        let field = openNote(app)
        field.tap()
        field.typeText("/return")
        XCTAssertFalse(app.buttons["session-command-return"].exists)
        XCTAssertTrue(app.staticTexts["session-command-unknown"].exists)
        XCTAssertEqual(app.buttons["send-session-note"].label, "Send note")
        XCTAssertTrue(app.buttons["send-session-note"].isEnabled)
    }

    private func launch(_ extra: [String: String] = [:], appearance: String = "Light") -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(extra.merging(["HIBOSS_DEMO_SESSION": "1"]) { first, _ in first })
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.buttons["session-composer-mode"].appears(timeout: 15))
        return app
    }

    private func openNote(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["session-composer-mode"].tap()
        app.buttons["Leave a note for session"].firstMatch.tap()
        let field = app.textFields["session-note-body"]
        XCTAssertTrue(field.appears(timeout: 5))
        return field
    }
}
