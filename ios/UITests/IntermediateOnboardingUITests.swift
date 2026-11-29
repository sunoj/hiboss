// Onboarding loading captures and inventory-only evidence for Settings-owned flows.
// Exports IntermediateOnboardingUITests; Settings views are never modified by this task.
// Dependencies: IntermediateCaptureCase and delayed demo device services.

import XCTest

final class IntermediateOnboardingUITests: IntermediateCaptureCase {
    func testLiveActivityControls() {
        launch(["HIBOSS_DEMO_ACTIVITY": "1"])
        let next = app.buttons["demo-activity-next"]
        XCTAssertTrue(next.appears(timeout: 8))
        let states = ["pending", "sending", "slow", "failed", "answered", "default", "elsewhere", "island"]
        for (index, state) in states.enumerated() {
            if index > 0 { next.tap() }
            if state == "island" {
                let badge = app.descendants(matching: .any)["limited-island-badge"].firstMatch
                XCTAssertTrue(badge.appears(timeout: 5))
                XCTAssertEqual(badge.frame.size.width, 28, accuracy: 1)
                XCTAssertEqual(badge.frame.size.height, 28, accuracy: 1)
            }
            capture("activity-\(state)")
        }
    }

    func testRestoreAndConnect() {
        launch(["HIBOSS_DEMO_RESTORE_DELAY_MS": "60000"])
        holdAndCapture("restore")
        launch(["HIBOSS_DEMO_ONBOARDING": "1", "HIBOSS_DEMO_CONNECT_DELAY_MS": "60000"])
        app.buttons["connect-use-boss-token"].tap()
        let connect = app.buttons[variant.contains("zh") ? "连接" : "Connect"].firstMatch
        XCTAssertTrue(connect.appears(timeout: 8))
        connect.tap()
        holdAndCapture("onboarding-connect")
    }

    func testPairingCanBeCancelledBeforeRedemption() {
        let link = "hiboss://pair?server=https%3A%2F%2Fhiboss.example.com&code=hb_pair_"
            + String(repeating: "a", count: 64)
        launch(["HIBOSS_DEMO_ONBOARDING": "1", "HIBOSS_DEMO_PAIRING_SCAN": link,
                "HIBOSS_DEMO_CONNECT_DELAY_MS": "60000"])
        let pending = app.staticTexts["connect-pairing-pending"]
        XCTAssertTrue(pending.appears(timeout: 8))
        XCTAssertFalse(app.buttons["join-request.approve"].exists)
        let cancel = app.buttons["connect-cancel-pairing"]
        reveal(cancel)
        cancel.tap()
        XCTAssertTrue(app.buttons["connect-scan-code"].appears(timeout: 5))
        XCTAssertFalse(pending.exists)
    }

    @MainActor
    func testAdmittedPairingCompletesWithoutCancelOrApproval() {
        let link = "hiboss://pair?server=https%3A%2F%2Fhiboss.example.com&code=hb_pair_"
            + String(repeating: "a", count: 64)
        launch(["HIBOSS_DEMO_ONBOARDING": "1", "HIBOSS_DEMO_PAIRING_SCAN": link,
                "HIBOSS_DEMO_PAIR_REDEMPTION_DELAY_MS": "20000"])
        let pending = app.staticTexts["connect-pairing-pending"]
        XCTAssertTrue(pending.appears(timeout: 8))
        XCTAssertTrue(app.buttons["connect-cancel-pairing"].disappears(timeout: 3))
        XCTAssertFalse(app.buttons["join-request.approve"].exists)
        capture("onboarding-pairing")
        XCTAssertTrue(app.staticTexts["connect-pairing-complete"].appears(timeout: 25))
        assertPairedValue("https://hiboss.example.com")
        assertPairedValue("7f3a-92c1-0b4e-d85a")
    }

    @MainActor
    private func assertPairedValue(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let matchingValue = NSPredicate(format: "label CONTAINS %@ OR value == %@", text, text)
        let element = app.descendants(matching: .any).matching(matchingValue).firstMatch
        XCTAssertTrue(element.exists, "Missing paired value \(text)", file: file, line: line)
    }

    func testOwnedPairingAndRequests() {
        launch(["HIBOSS_DEMO_PAIRING_DELAY_MS": "60000"])
        openSettings(variant.contains("zh") ? "配对其他设备" : "Pair another device")
        holdAndCapture("owned-pairing-code")
        launch(["HIBOSS_DEMO_PAIRING_POLL_DELAY_MS": "60000"])
        openSettings(variant.contains("zh") ? "配对其他设备" : "Pair another device")
        holdAndCapture("owned-pairing-poll")
        launch(["HIBOSS_DEMO_DEVICES_DELAY_MS": "60000"])
        openSettings(variant.contains("zh") ? "设备请求" : "Device Requests")
        holdAndCapture("owned-devices-load")
        launch(["HIBOSS_DEMO_JOIN_REQUEST": "jr-build", "HIBOSS_DEMO_DEVICES_DELAY_MS": "60000"])
        holdAndCapture("owned-device-detail")
        launch(["HIBOSS_DEMO_JOIN_REQUEST": "jr-build", "HIBOSS_DEMO_DEVICE_ACTION_DELAY_MS": "60000"])
        let approve = app.buttons["join-request.approve"].firstMatch
        reveal(approve)
        approve.tap()
        holdAndCapture("owned-device-approve")
    }

    func testOwnedSignin() {
        let link = "hiboss://signin?server=https%3A%2F%2Fhiboss.example.com&request="
            + String(repeating: "a", count: 32)
        launch(["HIBOSS_DEMO_SIGNIN_SCAN": link, "HIBOSS_DEMO_SIGNIN_DELAY_MS": "60000"])
        openSettings(variant.contains("zh") ? "登录 Mac" : "Sign in a Mac")
        holdAndCapture("owned-signin-load")
        launch(["HIBOSS_DEMO_SIGNIN_SCAN": link, "HIBOSS_DEMO_SIGNIN_ACTION_DELAY_MS": "60000"])
        openSettings(variant.contains("zh") ? "登录 Mac" : "Sign in a Mac")
        let approve = app.buttons["mac-signin.approve"].firstMatch
        reveal(approve)
        approve.tap()
        holdAndCapture("owned-signin-approve")
    }

    func testOwnedPreferencesAndCamera() {
        launch(["HIBOSS_DEMO_PREFERENCES_DELAY_MS": "120000"])
        openSettings(page: "settings-notifications")
        let loading = app.staticTexts[variant.contains("zh") ? "正在加载偏好设置…" : "Loading preferences…"]
        reveal(loading)
        holdAndCapture("owned-preferences-load")
        XCTAssertTrue(loading.exists, "The capture hook must still hold the read after the slow screenshot")
        launch(["HIBOSS_DEMO_PREFERENCES_SAVE_DELAY_MS": "60000"])
        openSettings(page: "settings-notifications")
        let toggle = app.switches["settings-private-notifications"].firstMatch
        reveal(toggle)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let save = app.buttons["settings-preferences-save"].firstMatch
        XCTAssertTrue(save.appears(timeout: 5))
        XCTAssertTrue(save.isHittable)
        save.tap()
        holdAndCapture("owned-preferences-save")
        XCTAssertFalse(save.isEnabled, "The capture hook must still hold the write")
        launch(["HIBOSS_DEMO_ONBOARDING": "1", "HIBOSS_DEMO_CAMERA_DELAY_MS": "60000"])
        let scanner = app.buttons["connect-scan-code"].firstMatch
        reveal(scanner)
        scanner.tap()
        holdAndCapture("owned-camera-permission")
    }

    func testOwnedNotificationRegistration() {
        launch(["HIBOSS_DEMO_PUSH_DELAY_MS": "60000"])
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.appears(timeout: 2) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(variant)-owned-notification-permission"
            shot.lifetime = .keepAlways
            add(shot)
            let allow = permission.buttons["Allow"].exists
                ? permission.buttons["Allow"] : permission.buttons["允许"]
            allow.tap()
        }
        launch(["HIBOSS_DEMO_PUSH_DELAY_MS": "60000"])
        openSettings(page: "settings-notifications")
        let label = variant.contains("zh") ? "正在注册这部手机…" : "Registering this phone…"
        let registering = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        reveal(registering)
        holdAndCapture("owned-push-register")
    }

    /// Settings v2 keeps owned flows one level down: Devices or Notifications.
    private func openSettings(page: String) {
        app.buttons["today-settings"].tap()
        let link = app.buttons[page].firstMatch
        XCTAssertTrue(link.appears(timeout: 8))
        link.tap()
    }

    private func openSettings(_ label: String) {
        openSettings(page: "settings-devices")
        let row = app.buttons[label].firstMatch
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.appears(timeout: 8))
        row.tap()
    }
}
