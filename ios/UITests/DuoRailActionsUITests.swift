// The folded Duo's session page keeps a compact composer, with jump-to-live on the side rail.
// Exports DuoRailActionsUITests (skipped off the Duo).
// Dependencies: XCTest and DemoLaunchSupport with the sess-deploy and threads demo fixtures.

import XCTest

@MainActor
final class DuoRailActionsUITests: XCTestCase {
    /// The folded Duo's outer display, the only simulator that draws the side rail.
    private static let foldedDuo = CGSize(width: 466, height: 678)

    override func setUpWithError() throws { continueAfterFailure = false }

    /// The boss's layout: a note being written, scrolled up so "Jump to live" applies. It captures
    /// on any device (the comparison shots) and measures only on the Duo.
    func testScrolledUpTranscriptKeepsMostOfTheHeight() throws {
        let app = launchDemo(["HIBOSS_DEMO_SESSION": "1"])
        // Only the folded Duo's rail is under test; a larger window may not scroll at all.
        try XCTSkipUnless(app.frame.size == Self.foldedDuo, "needs the folded Duo's side rail")
        chooseNoteMode(app)
        app.swipeDown()
        XCTAssertTrue(app.buttons["jump-to-live"].appears(timeout: 5))
        captureDemoScreenshot(app, name: "duo-rail-scrolled-up", test: self)
        let composer = app.descendants(matching: .any)["session-reply-composer"].frame
        let transcript = visibleTranscript(app, composer: composer)
        let report = "transcript \(transcript.height) pt, composer \(composer.height) pt, "
            + "screen \(app.frame.height) pt"
        let measured = XCTAttachment(string: report)
        measured.name = "duo-rail-heights"
        measured.lifetime = .keepAlways
        add(measured)
        XCTAssertGreaterThanOrEqual(transcript.height, 470, report)
        XCTAssertLessThanOrEqual(composer.height, 110, report)
        XCTAssertFalse(app.staticTexts["0 / 4000"].exists, "the counter shows only near the limit")
    }

    func testNoteComposerUsesTheBottomEdgeBesideTheRail() throws {
        let app = try launch(["HIBOSS_DEMO_SESSION": "1"])
        chooseNoteMode(app)
        let field = app.textFields["session-note-body"]
        let send = app.buttons["send-session-note"]
        let gap = app.frame.maxY - send.frame.maxY
        captureDemoScreenshot(app, name: "duo-note-composer-bottom", test: self)
        XCTAssertGreaterThanOrEqual(gap, 8)
        XCTAssertLessThanOrEqual(gap, 16, "Space below the composer row: \(gap) pt")
        XCTAssertTrue(field.isHittable)
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.appears(timeout: 5))
        XCTAssertLessThanOrEqual(send.frame.maxY, keyboard.frame.minY + 1)
        field.typeText("Draft")
        XCTAssertTrue(send.isEnabled)
    }

    /// The rail button restores live following at the newest message.
    func testJumpToLiveOnTheRailScrollsToTheNewestItem() throws {
        let app = try launch(["HIBOSS_DEMO_SESSION": "1", "HIBOSS_DEMO_TRANSCRIPT_NEWER_DELAY_MS": "12000"])
        let start = app.staticTexts["decision-ticket-question"]
        XCTAssertTrue(start.appears(timeout: 10))
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        let transcript = app.scrollViews["session-transcript"]
        let middle = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.15, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 40)))
        XCTAssertFalse(start.isHittable)
        let jump = app.buttons["jump-to-live"]
        XCTAssertTrue(jump.appears(timeout: 5))
        let connection = app.descendants(matching: .any)["session-connection"]
        XCTAssertTrue(connection.exists)
        assertOnRail(connection, separatedFrom: jump, in: app)
        assertOnRail(jump, separatedFrom: connection, in: app)
        XCTAssertTrue(jump.label.hasPrefix("Jump to live"), jump.label)
        let latest = app.staticTexts["A newer release update.\nMore context follows."]
        XCTAssertTrue(latest.appears(timeout: 20))
        jump.tap()
        XCTAssertTrue(jump.disappears(timeout: 5))
        XCTAssertTrue(latest.isHittable, "The rail returns to the latest message")
    }

    func testNoteTargetPickerInTheComposerSwitchesTheTarget() throws {
        let app = try launch(["HIBOSS_DEMO_SESSION": "1"])
        let mode = app.buttons["session-composer-mode"]
        XCTAssertTrue(mode.appears(timeout: 15))
        let composer = app.descendants(matching: .any)["session-reply-composer"]
        XCTAssertTrue(composer.frame.contains(mode.frame))
        XCTAssertTrue(mode.isHittable)
        XCTAssertEqual(mode.label, "Choose reply target")
        chooseNoteMode(app)
        XCTAssertEqual(mode.label, "Leave a note for session")
        XCTAssertFalse(app.textFields["session-reply-draft"].exists)
        mode.tap()
        let reply = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Custom answer to:'"
            + " OR label BEGINSWITH 'Replying to:'")).firstMatch
        XCTAssertTrue(reply.appears(timeout: 5))
        reply.tap()
        XCTAssertTrue(app.textFields["session-reply-draft"].appears(timeout: 5))
        XCTAssertFalse(app.textFields["session-note-body"].exists)
    }

    @MainActor func testFoldedBoxShowsFourSquarePreviewsAcrossTheSinglePage() throws {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_TAB": "box", "HIBOSS_DEMO_BOX_V2": "1"])
        app.launchConfiguredDemo()
        try XCTSkipUnless(app.windows.firstMatch.frame.size == Self.foldedDuo)
        app.tapBoxChip("box-filter-image")
        let tiles = ["demo-image", "demo-grid-1", "demo-grid-2", "demo-grid-3"].map {
            app.buttons["box-item-" + $0]
        }
        XCTAssertTrue(tiles[0].appears(timeout: 10))
        for tile in tiles {
            XCTAssertTrue(tile.isHittable)
            XCTAssertEqual(tile.frame.minY, tiles[0].frame.minY, accuracy: 2)
            XCTAssertEqual(tile.frame.width, tile.frame.height, accuracy: 2)
        }
        XCTAssertLessThan(tiles[2].frame.maxX, tiles[3].frame.midX)
        captureDemoScreenshot(app, name: "folded-box-images", test: self)
    }

    func testFoldedTodayKeepsOneCardBesideTheRailWithAnOldDemoArgument() throws {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_RETIRED_ID": "c3", "HIBOSS_PANELS_DEMO": "1"])
        app.launchArguments += ["-HibossTwoColumnMinWidth", "400", "-AppleLanguages", "(en)",
                                "-AppleInterfaceStyle", "Dark"]
        app.launchConfiguredDemo()
        try XCTSkipUnless(app.frame.size == Self.foldedDuo, "needs the folded Duo's side rail")

        let first = app.buttons["home-message-c5"]
        XCTAssertTrue(first.appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["today-ticket-position"].exists, "the outer display shows the card deck")
        first.swipeLeft()
        let question = app.buttons["home-message-c1"]
        let rail = app.buttons["today-connection"]
        XCTAssertTrue(question.appears(timeout: 5))
        let deadline = app.staticTexts["decision-deadline"].firstMatch
        XCTAssertTrue(deadline.isHittable)
        XCTAssertLessThanOrEqual(question.frame.maxY, deadline.frame.minY)
        XCTAssertLessThan(deadline.frame.height, 28, "default-size timing occupies a secondary text line")
        XCTAssertGreaterThan(question.frame.width, app.frame.width / 2)
        XCTAssertTrue(rail.isHittable)
        XCTAssertLessThan(question.frame.maxX, rail.frame.minX)
        for choice in ["Approve", "Reject"] {
            let button = app.buttons[choice]
            XCTAssertTrue(button.isHittable, choice)
            XCTAssertTrue(app.frame.contains(button.frame), choice)
        }
        let watching = app.descendants(matching: .any)["today-watching"].firstMatch
        let tiles = watching.buttons.allElementsBoundByIndex.filter { $0.identifier != "today-watching-all" }
        XCTAssertEqual(tiles.count, 2)
        for tile in tiles {
            XCTAssertTrue(app.frame.contains(tile.frame))
            XCTAssertLessThanOrEqual(tile.frame.maxX, rail.frame.minX)
        }
        XCTAssertFalse(app.buttons["decision-ticket-open"].exists)
        captureDemoScreenshot(app, name: "duo-folded-today", test: self)
        question.tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 5))
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
            .firstMatch
        XCTAssertTrue(back.appears(timeout: 5), "the pushed decision has a system Back control")
        XCTAssertTrue(app.staticTexts["message-question"].isHittable)
        XCTAssertTrue(app.buttons["Sessions"].firstMatch.isHittable)
        captureDemoScreenshot(app, name: "duo-folded-decision", test: self)
        back.tap()
        XCTAssertTrue(question.isHittable)
        XCTAssertEqual(app.staticTexts["today-ticket-position"].label, "2 of 3")
    }

    private func launch(_ environment: [String: String]) throws -> XCUIApplication {
        let app = launchDemo(environment)
        try XCTSkipUnless(app.frame.size == Self.foldedDuo, "needs the folded Duo's side rail")
        return app
    }

    private func launchDemo(_ environment: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(environment)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 15))
        return app
    }

    private func chooseNoteMode(_ app: XCUIApplication) {
        let mode = app.buttons["session-composer-mode"]
        XCTAssertTrue(mode.appears(timeout: 15))
        mode.tap()
        app.buttons["Leave a note for session"].firstMatch.tap()
        XCTAssertTrue(app.textFields["session-note-body"].appears(timeout: 5))
    }

    private func assertOnRail(_ control: XCUIElement, separatedFrom peer: XCUIElement,
                              in app: XCUIApplication) {
        let frame = control.frame
        let frames = "\(frame); peer \(peer.frame)"
        XCTAssertGreaterThan(frame.midX, app.frame.maxX - 96)
        XCTAssertEqual(frame.midX, peer.frame.midX, accuracy: 8, frames)
        // XCUI exposes a smaller frame than the system's glass slot.
        XCTAssertGreaterThanOrEqual(frame.width, 28, frames)
        XCTAssertGreaterThanOrEqual(frame.height, 36, frames)
        XCTAssertFalse(frame.intersects(peer.frame), frames)
        XCTAssertGreaterThanOrEqual(abs(frame.midY - peer.frame.midY), 44, frames)
        XCTAssertTrue(control.isHittable)
    }

    private func visibleTranscript(_ app: XCUIApplication, composer: CGRect) -> CGRect {
        let top = app.navigationBars.firstMatch.frame.maxY
        let available = CGRect(x: 0, y: top, width: app.frame.width, height: max(0, composer.minY - top))
        return app.scrollViews["session-transcript"].frame.intersection(available)
    }
}
