// Shared XCUIApplication launch helpers for demo-mode UI tests.
// Exports: demo launch, fast element waits, screenshot capture and pullToRefresh helpers.
// Dependencies: XCTest.

import XCTest

/// Gives each UI test a new application handle and stops the case at its first failed step.
class AppUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }
}

extension XCTestCase {
    func retainScreenshot(_ screenshot: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIApplication {
    /// Demo deep-link flags that must not leak across launches. Simulator
    /// `launchctl setenv HIBOSS_DEMO_SESSION` (used by some screenshot flows) persists
    /// into every later process — including XCTest — and would push the session
    /// transcript over Inbox / Resolved / Progress unless we blank the unused keys.
    private static let demoRouteKeys = [
        "HIBOSS_DEMO_NOTE_VIEWER",
        "HIBOSS_DEMO_NOTE_FAILS",
        "HIBOSS_DEMO_NOTE_DELAY_MS",
        "HIBOSS_DEMO_NOTES_NO_MESSAGES",
        "HIBOSS_DEMO_OPEN",
        "HIBOSS_DEMO_RETIRED_ID",
        "HIBOSS_DEMO_NOTIFICATION_OPEN",
        "HIBOSS_DEMO_NOTIFICATION_PREVIEW",
        "HIBOSS_DEMO_SESSION",
        "HIBOSS_DEMO_BOT",
        "HIBOSS_DEMO_BOT_NOTIFY_FAILS",
        "HIBOSS_DEMO_BOT_ROLE",
        "HIBOSS_DEMO_BOT_PROPOSE",
        "HIBOSS_DEMO_BOT_CHANGED",
        "HIBOSS_DEMO_SESSION_TAKEOVER_DELAY_MS",
        "HIBOSS_DEMO_GRID_DEADLINE_SECONDS",
        "HIBOSS_DEMO_THREADS",
        "HIBOSS_DEMO_SESSION_READS",
        "HIBOSS_DEMO_PROGRESS_UNREAD",
        "HIBOSS_DEMO_PEERS",
        "HIBOSS_DEMO_RESOLVED",
        "HIBOSS_DEMO_PANEL_OPEN",
        "HIBOSS_DEMO_JOIN_REQUEST",
        "HIBOSS_DEMO_OPTION_MEDIA",
        "HIBOSS_DEMO_MARKDOWN",
        "HIBOSS_DEMO_MARKDOWN_IMAGES",
        "HIBOSS_DEMO_ATTACHMENTS",
        "HIBOSS_DEMO_BOX_FILE",
        "HIBOSS_DEMO_BOX_V2",
        "HIBOSS_DEMO_BOX_MEDIA_FAILURE",
        "HIBOSS_DEMO_EMPTY",
        "HIBOSS_DEMO_ONBOARDING",
        "HIBOSS_DEMO_PAIRING_SCAN",
        "HIBOSS_DEMO_PAIR_REDEMPTION_DELAY_MS",
        "HIBOSS_DEMO_SETTINGS_GEOMETRY",
        "HIBOSS_DEMO_CONNECTION",
        "HIBOSS_DEMO_SESSIONS_EMPTY",
        "HIBOSS_DEMO_TEXT_ASK",
        "HIBOSS_DEMO_STABLE_DEADLINES",
        "HIBOSS_PANELS_DEMO",
        "HIBOSS_DEMO_HISTORY_DELAY_MS",
        "HIBOSS_DEMO_MESSAGE_DELAY_MS",
        "HIBOSS_DEMO_REFRESH_FAILS",
        "HIBOSS_DEMO_REPLY_DELAY_MS",
        "HIBOSS_DEMO_REQUESTS_DELAY_MS",
        "HIBOSS_DEMO_REQUESTS_READY_DELAY_MS",
        "HIBOSS_DEMO_REQUESTS_STREAM",
        "HIBOSS_DEMO_PANELS_DELAY_MS",
        "HIBOSS_DEMO_QUESTIONNAIRES_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_REFRESH_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_RESYNC_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_UNAVAILABLE",
        "HIBOSS_DEMO_TRANSCRIPT_EMPTY_FAILURE",
        "HIBOSS_DEMO_TRANSCRIPT_RECOVERABLE",
        "HIBOSS_DEMO_SESSION_AGENT",
        "HIBOSS_DEMO_TRANSCRIPT_NEWER_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_CONNECTION_DELAY_MS",
        "HIBOSS_DEMO_PROGRESS_DELAY_MS",
        "HIBOSS_DEMO_PROGRESS_MORE_DELAY_MS",
        "HIBOSS_DEMO_LIKE_DELAY_MS",
        "HIBOSS_DEMO_MEDIA_DELAY_MS",
        "HIBOSS_DEMO_REPLY_FAILS",
        "HIBOSS_DEMO_NATIVE_PANEL",
        "HIBOSS_DEMO_METRIC_PANEL",
        "HIBOSS_DEMO_SESSION_CARDS",
        "HIBOSS_DEMO_QUESTIONS_DELAY_MS",
        "HIBOSS_DEMO_SUBMISSION_DELAY_MS",
        "HIBOSS_DEMO_RECOVERY_DELAY_MS",
        "HIBOSS_DEMO_PREFERENCE_DELAY_MS",
        "HIBOSS_DEMO_WEB_DELAY_MS",
        "HIBOSS_DEMO_VIDEO_DELAY_MS",
        "HIBOSS_DEMO_CONNECT_DELAY_MS",
        "HIBOSS_DEMO_RESTORE_DELAY_MS",
        "HIBOSS_DEMO_TRANSCRIPT_EARLIER_DELAY_MS",
        "HIBOSS_DEMO_PAIRING_DELAY_MS",
        "HIBOSS_DEMO_PAIRING_POLL_DELAY_MS",
        "HIBOSS_DEMO_DEVICES_DELAY_MS",
        "HIBOSS_DEMO_DEVICE_ACTION_DELAY_MS",
        "HIBOSS_DEMO_SIGNIN_DELAY_MS",
        "HIBOSS_DEMO_SIGNIN_ACTION_DELAY_MS",
        "HIBOSS_DEMO_REFRESH_DELAY_MS",
        "HIBOSS_DEMO_ACTIVITY",
        "HIBOSS_DEMO_SHARE",
        "HIBOSS_DEMO_PREFERENCES_DELAY_MS",
        "HIBOSS_DEMO_PREFERENCES_SAVE_DELAY_MS",
        "HIBOSS_DEMO_PUSH_DELAY_MS",
        "HIBOSS_DEMO_CAMERA_DELAY_MS",
        "HIBOSS_DEMO_PANEL_FRESHNESS",
        "HIBOSS_DEMO_PAIRING_TTL",
        "HIBOSS_DEMO_SIGNIN_SCAN",
        "HIBOSS_DEMO_SETTINGS_DELAY_MS",
        "HIBOSS_DEMO_SETTINGS_DELAY_OPERATION",
        "HIBOSS_DEMO_SETTINGS_FAILURE",
        "HIBOSS_DEMO_REQUESTS_EMPTY",
        "HIBOSS_DEMO_PREFERENCES_DELAY_MS",
        "HIBOSS_DEMO_PREFERENCES_FAIL",
        "HIBOSS_TAB",
    ]

    /// Scrolls a session action fully clear of the navigation bar and bottom composer.
    func revealSessionControl(_ control: XCUIElement) {
        let transcript = scrollViews["session-transcript"]
        let composer = descendants(matching: .any)["session-reply-composer"]
        for _ in 0..<20 {
            let top = navigationBars.firstMatch.frame.maxY + 8
            let bottom = composer.frame.minY - 8
            let frame = control.frame
            if control.exists, frame.minY >= top, frame.maxY <= bottom {
                XCTAssertTrue(control.isHittable)
                return
            }
            let direction: CGFloat = control.exists && frame.minY < top ? 0.18 : -0.18
            let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + direction))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTFail("Session control must be fully visible before interaction")
    }

    /// Sets `HIBOSS_DEMO=1`, clears stale route flags, then applies `extra` overrides.
    func configureDemoLaunch(_ extra: [String: String] = [:]) {
        launchEnvironment["HIBOSS_DEMO"] = "1"
        for key in Self.demoRouteKeys {
            launchEnvironment[key] = ""
        }
        launchEnvironment["HIBOSS_DEMO_STABLE_DEADLINES"] = "1"
        for (key, value) in extra {
            launchEnvironment[key] = value
        }
    }

    /// A simulator cold launch can omit its injected environment; retry only when
    /// the captured onboarding field proves that the demo never started.
    func launchConfiguredDemo() {
        // `TEST_RUNNER_HIBOSS_UI_LANDSCAPE=1` runs a suite on a landscape device (the two-column layout).
        if ProcessInfo.processInfo.environment["HIBOSS_UI_LANDSCAPE"] == "1" {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        launch()
        // `launch()` has already waited for the app to idle, so a lost environment shows at once.
        if launchEnvironment["HIBOSS_DEMO"] == "1", launchEnvironment["HIBOSS_DEMO_ONBOARDING"] != "1",
           buttons["connect-use-boss-token"].appears(timeout: 0.3) {
            XCTContext.runActivity(named: "relaunch: first launch lost its demo environment") { _ in }
            terminate()
            launch()
        }
    }
}

extension XCUIApplication {
    /// A session pins its first open decision in full; later ones are rows until tapped.
    func expandPinnedDecision(_ id: String) {
        let row = buttons["needs-row-\(id)"]
        guard row.appears(timeout: 5) else { return }
        for _ in 0..<6 where !row.isHittable { swipeUp() }
        row.tap()
    }

    func openSessionDetails() {
        let title = buttons["session-title"]
        XCTAssertTrue(title.appears(timeout: 10))
        title.tap()
    }

    func openSessionHistory() {
        openSessionDetails()
        let history = buttons["Message history"]
        XCTAssertTrue(history.appears(timeout: 5))
        if !history.isHittable {
            for _ in 0..<6 where !history.isHittable { swipeUp() }
        }
        history.tap()
    }

    /// Backs out of a thread, and any screen pushed on it, to where the tabs are.
    func leaveSession() {
        for _ in 0..<3 where !tabBars.firstMatch.isHittable {
            navigationBars.buttons.firstMatch.tap()
            _ = tabBars.buttons.firstMatch.waitForExistence(timeout: 2)
        }
    }

    /// Sessions › History › All messages: the full message list (it replaced the Messages segment).
    func openAllMessages() {
        let history = buttons["sessions-history"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let all = segmentedControls["history-segments"].buttons.firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
    }
}

extension XCUIElement {
    /// `waitForExistence` first checks about a second after it is called, so every call costs at
    /// least that long. These check at once, then every 0.1 s, with the same timeout semantics.
    func appears(timeout: TimeInterval) -> Bool { poll(timeout) { exists } }
    func disappears(timeout: TimeInterval) -> Bool { poll(timeout) { !exists } }

    private func poll(_ timeout: TimeInterval, _ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !done() {
            if Date() >= deadline { return false }
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.1)))
        }
        return true
    }
}

/// Retains XCTest evidence and optionally holds the surface for a host-side simulator capture.
@MainActor
func captureDemoScreenshot(_ app: XCUIApplication, name: String, test: XCTestCase) {
    XCTContext.runActivity(named: "capture-\(name)") { _ in
        test.retainScreenshot(app.screenshot(), named: name)
        if let seconds = Double(ProcessInfo.processInfo.environment["HIBOSS_CAPTURE_HOLD_SECONDS"] ?? "") {
            let started = Date()
            let held = test.expectation(for: NSPredicate { _, _ in
                Date().timeIntervalSince(started) >= seconds
            }, evaluatedWith: app)
            test.wait(for: [held], timeout: seconds + 2)
        }
    }
}

/// A slow drag from the top of the content, which a quick `swipeDown()` does not reliably make.
func pullToRefresh(_ app: XCUIApplication) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
    start.press(
        forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
}
