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

    /// The rail button restores live following and brings the pinned question back into view.
    func testJumpToLiveOnTheRailScrollsToTheNewestItem() throws {
        let app = try launch(["HIBOSS_DEMO_SESSION": "1"])
        let start = app.staticTexts["decision-ticket-question"]
        XCTAssertTrue(start.appears(timeout: 10))
        let initialY = start.frame.minY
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
        jump.tap()
        XCTAssertTrue(jump.disappears(timeout: 5))
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.frame.minY, initialY, accuracy: 8, "The rail returns to the question at the top")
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

    func testWideDemoKeepsTodayRowsBesideTheSelectedTicketOnTheRailDevice() throws {
        let app = XCUIApplication()
        app.configureDemoLaunch()
        app.launchArguments += ["-HibossTwoColumnMinWidth", "400"]
        app.launchConfiguredDemo()
        try XCTSkipUnless(app.frame.size == Self.foldedDuo, "needs the folded Duo's side rail")

        let row = app.buttons["home-message-c1"]
        XCTAssertTrue(row.appears(timeout: 10))
        XCTAssertTrue(row.isHittable)
        row.tap()
        let ticket = app.buttons["decision-ticket-open"]
        XCTAssertTrue(ticket.appears(timeout: 5))
        XCTAssertTrue(row.isSelected)
        XCTAssertLessThanOrEqual(row.frame.maxX, ticket.frame.minX)
        captureDemoScreenshot(app, name: "duo-forced-two-columns", test: self)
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
