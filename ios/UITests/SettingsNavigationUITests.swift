// Settings navigation, draft retention, delayed recovery and security review from notification links.
// Exports: SettingsNavigationUITests; all launches use launchConfiguredDemo().
// Dependencies: XCTest, DemoLaunchSupport, Settings-only demo operation hooks.

import XCTest

final class SettingsNavigationUITests: AppUITestCase {

    private func launch(_ extra: [String: String] = [:]) {
        app.configureDemoLaunch(extra)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.buttons["today-settings"].appears(timeout: 8))
        app.buttons["today-settings"].tap()
    }

    private func openDevices(_ name: String) {
        app.buttons["settings-devices"].tap()
        app.buttons[name].tap()
    }

    private func toggle(_ control: XCUIElement) {
        let previous = control.value as? String
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertNotEqual(control.value as? String, previous, "the switch must change before saving")
    }

    func testSettingsStaysInsideTheSafeAreaAndShowsPairingIdentity() {
        launch(["HIBOSS_DEMO_SETTINGS_GEOMETRY": "1"])
        let close = app.buttons["settings-close"]
        XCTAssertTrue(close.appears(timeout: 5))
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.frame.contains(close.frame))
        assertSettingsCellsInsideSafeArea()
        shot("p5a-settings-root")
        close.tap()
        XCTAssertTrue(close.disappears(timeout: 5))

        app.buttons["today-settings"].tap()
        app.buttons["settings-connection"].tap()
        assertConnectionIdentityAndCopiedKey()

        app.buttons["settings-back"].tap()
        app.buttons["settings-devices"].tap()
        let review = app.buttons["settings-review-jr-build"]
        XCTAssertTrue(review.appears(timeout: 5))
        assertSettingsCellsInsideSafeArea()
        shot("p5a-settings-devices")
        review.tap()
        let code = app.staticTexts["join-request.code"]
        XCTAssertTrue(code.appears(timeout: 5))
        XCTAssertEqual(code.label, "Verification code 4 8 2 9 1 3")
        assertSettingsCellsInsideSafeArea()
        shot("p5a-settings-device-review")
    }

    private func assertConnectionIdentityAndCopiedKey() {
        let state = app.descendants(matching: .any)["settings-connection-state"].firstMatch
        XCTAssertTrue(state.appears(timeout: 5))
        let live = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Live'"), object: state)
        XCTAssertEqual(XCTWaiter.wait(for: [live], timeout: 5), .completed)
        let fingerprint = app.descendants(matching: .any)["settings-signing-fingerprint"].firstMatch
        XCTAssertTrue(fingerprint.isHittable)
        let copy = app.buttons["settings-signing-copy"]
        XCTAssertTrue(copy.isHittable)
        XCTAssertEqual(copy.label, "Copy key for agents")
        assertSettingsCellsInsideSafeArea()
        shot("p5a-settings-connection")
        copy.tap()
        XCTAssertEqual(copy.label, "Copied")
        let shownFingerprint = fingerprint.label + (fingerprint.value as? String ?? "")
        XCTAssertTrue(shownFingerprint.contains("aYvq-Y9xE-o0Rm-P_FC"))
        let publicKey = "BGsX0fLhLEJH-Lzm5WOkQPJ3A32BLeszoPShOUXYmMKW"
            + "T-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"
        let keyID = "aYvqY9xEo0RmP_FCmuoQhC3ye2uZHvJYZrLGwCzcxb4"
        let json = #"{"boss_id":"demo-boss","client_kind":"ios","key_id":""# + keyID
            + #"","public_key":""# + publicKey + #""}"#
        let encoded = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(copy.value as? String, "hiboss-boss-key:" + encoded)
    }

    private func assertSettingsCellsInsideSafeArea() {
        let boundary = app.descendants(matching: .any)["settings-window-boundary"].firstMatch
        XCTAssertTrue(boundary.appears(timeout: 5))
        guard let measuredEdge = Double(boundary.label) else {
            XCTFail("Missing trailing safe-area boundary")
            return
        }
        let edge = CGFloat(measuredEdge)
        if ProcessInfo.processInfo.environment["HIBOSS_P5A_EXPECT_RAIL"] == "1" {
            XCTAssertGreaterThan(app.frame.maxX - edge, 0, "The folded Duo must have a trailing rail")
        }
        let cells = app.cells.allElementsBoundByIndex
        XCTAssertFalse(cells.isEmpty)
        for cell in cells {
            XCTAssertFalse(cell.frame.isEmpty, cell.debugDescription)
            XCTAssertLessThanOrEqual(cell.frame.maxX, edge + 1, cell.debugDescription)
        }
    }

    func testRootShowsConnectionAndDeviceTasksWithoutOpeningSubpages() {
        launch()
        let connection = app.buttons["settings-connection"]
        let devices = app.buttons["settings-devices"]
        XCTAssertTrue(connection.appears(timeout: 5))
        XCTAssertTrue(devices.label.contains("Pair another device"), devices.label)
        XCTAssertLessThan(connection.frame.maxY, devices.frame.minY)
        XCTAssertTrue(app.buttons["settings-notifications"].isHittable)
        XCTAssertTrue(app.buttons["settings-about"].isHittable)
        shot("settings-overview")
    }

    func testRootHasFiveRowsAndSignOutWithinReach() {
        launch()
        XCTAssertEqual(app.cells.count, 5)
        XCTAssertTrue(app.buttons["settings-sign-out"].isHittable)
        XCTAssertFalse(app.buttons["Pair another device"].exists)
        app.buttons["settings-connection"].tap()
        XCTAssertTrue(app.staticTexts["This phone is connected to your server."].appears(timeout: 5))
    }

    func testFailedSaveKeepsInputAndNavigationKeepsTheDraft() {
        launch(["HIBOSS_DEMO_PREFERENCES_FAIL": "1"])
        openQuietHours()
        let mute = app.switches["settings-quiet-hours"]
        XCTAssertTrue(mute.appears(timeout: 5))
        for _ in 0..<3 where !mute.isHittable { app.swipeUp() }
        toggle(mute)
        XCTAssertTrue(app.buttons["settings-preferences-save"].appears(timeout: 5))
        app.buttons["settings-preferences-save"].tap()
        let retry = app.buttons["settings-preferences-retry"]
        for _ in 0..<4 where !retry.isHittable { app.swipeUp() }
        XCTAssertTrue(retry.appears(timeout: 5))
        shot("en-state-save-failed")
        app.buttons["settings-back"].tap()
        XCTAssertTrue(app.buttons["settings-preferences-save"].isEnabled)
        app.buttons["settings-quiet-hours-link"].tap()
        XCTAssertEqual(app.switches["settings-quiet-hours"].value as? String, "0")
        XCTAssertTrue(app.buttons["settings-preferences-save"].isEnabled)
    }

    func testLongSaveDisablesOnlySaveAndAllowsAnotherEdit() {
        launch(["HIBOSS_DEMO_PREFERENCES_SAVE_DELAY_MS": "12000"])
        openQuietHours()
        let mute = app.switches["settings-quiet-hours"]
        XCTAssertTrue(mute.appears(timeout: 5))
        for _ in 0..<3 where !mute.isHittable { app.swipeUp() }
        toggle(mute)
        XCTAssertTrue(app.buttons["settings-preferences-save"].appears(timeout: 5))
        app.buttons["settings-preferences-save"].tap()
        XCTAssertFalse(app.buttons["settings-preferences-save"].isEnabled)
        XCTAssertTrue(mute.isEnabled)
        toggle(mute)
        let wait = app.staticTexts["Taking longer than usual. Check your connection."]
        for _ in 0..<3 where !wait.exists { app.swipeUp() }
        XCTAssertTrue(wait.appears(timeout: 12))
        shot("en-state-save-long")
        XCTAssertTrue(app.buttons["settings-preferences-save"].appears(timeout: 8))
        let enabled = NSPredicate(format: "enabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: enabled,
            evaluatedWith: app.buttons["settings-preferences-save"])], timeout: 8), .completed)
    }

    func testPairingLongWaitExplainsAndOffersClose() {
        launch(["HIBOSS_DEMO_SETTINGS_DELAY_MS": "16000", "HIBOSS_DEMO_SETTINGS_DELAY_OPERATION": "pairing"])
        openDevices("Pair another device")
        XCTAssertTrue(app.staticTexts["Requesting a pairing code…"].appears(timeout: 5))
        let longWait = app.staticTexts["Taking longer than usual. Check your connection."]
        XCTAssertTrue(longWait.appears(timeout: 12))
        XCTAssertTrue(app.buttons["Close"].isEnabled)
        shot("en-state-pair-long")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Sign in a Mac"].appears(timeout: 5))
    }

    func testPairingPermissionDenialKeepsItsExactRoleMessage() {
        launch(["HIBOSS_DEMO_SETTINGS_FAILURE": "pairing-denied"])
        openDevices("Pair another device")
        XCTAssertTrue(app.staticTexts["Your role cannot pair devices"].appears(timeout: 5))
        XCTAssertFalse(app.buttons["Copy Link"].exists)
        shot("en-state-pair-denied")
    }

    func testPushedJoinRequestStillOpensItsVerificationReview() {
        app.configureDemoLaunch(["HIBOSS_DEMO_JOIN_REQUEST": "jr-build"])
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["join-request.code"].appears(timeout: 8))
        XCTAssertTrue(app.staticTexts["Name, build-box-2"].exists)
        XCTAssertTrue(app.staticTexts["Host, build-box-2.local"].exists)
        XCTAssertTrue(app.buttons["join-request.approve"].isEnabled)
        app.buttons["join-request.approve"].tap()
        XCTAssertTrue(app.staticTexts["build-box-2 can now join"].appears(timeout: 5))
    }

    func testFailedApprovalKeepsTheCodeAndCloseEnabled() {
        launch(["HIBOSS_DEMO_SETTINGS_FAILURE": "approval"])
        openDevices("Device Requests")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'build-box-2'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["join-request.code"].appears(timeout: 5))
        app.buttons["join-request.approve"].tap()
        XCTAssertTrue(app.staticTexts["join-request.code"].exists)
        XCTAssertTrue(app.buttons["settings-back"].isEnabled)
        XCTAssertTrue(app.buttons["join-request.approve"].isEnabled)
        shot("en-state-approval-failed")
    }

    func testDeviceRequestLoadFailureOffersRetry() {
        launch(["HIBOSS_DEMO_SETTINGS_FAILURE": "requests"])
        openDevices("Device Requests")
        XCTAssertTrue(app.staticTexts["Device requests unavailable"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["Try again"].isEnabled)
        shot("en-state-requests-failed")
    }

    func testEmptyDeviceRequestsExplainWhatWillAppear() {
        launch(["HIBOSS_DEMO_REQUESTS_EMPTY": "1"])
        openDevices("Device Requests")
        XCTAssertTrue(app.staticTexts["No device requests"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["New machines appear here when they ask to join."].exists)
        shot("en-state-requests-empty")
    }

    func testApprovalInFlightKeepsTheCodeAndCloseUsable() {
        launch(["HIBOSS_DEMO_SETTINGS_DELAY_MS": "12000", "HIBOSS_DEMO_SETTINGS_DELAY_OPERATION": "approval"])
        openDevices("Device Requests")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'build-box-2'")).firstMatch.tap()
        app.buttons["join-request.approve"].tap()
        XCTAssertFalse(app.buttons["join-request.approve"].isEnabled)
        XCTAssertTrue(app.staticTexts["join-request.code"].exists)
        XCTAssertTrue(app.buttons["settings-back"].isEnabled)
        shot("en-state-approval-pending")
    }

    func testFailedMacApprovalKeepsTheScannedIdentity() {
        let request = String(repeating: "ab", count: 16)
        launch([
            "HIBOSS_DEMO_SETTINGS_FAILURE": "signin-approval",
            "HIBOSS_DEMO_SIGNIN_SCAN":
                "hiboss://signin?server=https%3A%2F%2Fhiboss.example.com&request=\(request)",
        ])
        openDevices("Sign in a Mac")
        XCTAssertTrue(app.buttons["mac-signin.approve"].appears(timeout: 5))
        app.buttons["mac-signin.approve"].tap()
        XCTAssertTrue(app.buttons["mac-signin.scan-again"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["Calls itself, Studio MacBook Pro"].exists)
        XCTAssertTrue(app.staticTexts["Location, NL · Amsterdam"].exists)
        shot("en-state-mac-approval-failed")
    }

    func testPriorityDeliveryCanBeChangedAndSavedFromNotifications() {
        launch()
        app.buttons["settings-notifications"].tap()
        let critical = app.buttons["settings-push-critical"]
        for _ in 0..<5 where !critical.isHittable { app.swipeUp() }
        critical.tap()
        XCTAssertTrue(app.buttons["Off"].appears(timeout: 5))
        app.buttons["Off"].tap()
        XCTAssertTrue(app.buttons["settings-preferences-save"].appears(timeout: 5))
        app.buttons["settings-preferences-save"].tap()
        XCTAssertTrue(app.buttons["settings-preferences-save"].disappears(timeout: 5))
        app.buttons["settings-back"].tap()
        app.buttons["settings-notifications"].tap()
        for _ in 0..<5 where !critical.isHittable { app.swipeUp() }
        XCTAssertTrue(critical.label.contains("Off"))
        for priority in ["high", "normal"] {
            let control = app.buttons["settings-push-\(priority)"]
            XCTAssertTrue(control.exists)
            XCTAssertFalse(control.label.contains("Off"))
        }
        XCTAssertFalse(app.buttons["settings-channel-low"].exists)
    }

    private func openQuietHours() {
        app.buttons["settings-notifications"].tap()
        let quietHours = app.buttons["settings-quiet-hours-link"]
        for _ in 0..<5 where !quietHours.isHittable { app.swipeUp() }
        quietHours.tap()
    }

    private func shot(_ name: String) {
        retainScreenshot(app.screenshot(), named: name)
    }
}
