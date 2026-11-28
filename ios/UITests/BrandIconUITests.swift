// End-to-end coverage for the brand artwork shown during onboarding.
// Exports: BrandIconUITests, preventing the placeholder lettermark from returning.
// Dependencies: XCTest and the onboarding preview launch environment.

import XCTest

@MainActor
final class BrandIconUITests: XCTestCase {
    func testOnboardingUsesTheMacStyleBrandIcon() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_ONBOARDING": "1"])
        app.launchConfiguredDemo()

        XCTAssertTrue(app.images["hiboss-brand-icon"].appears(timeout: 5))
        XCTAssertFalse(app.staticTexts["h"].exists)
    }

    func testCancellingPairingPreservesTheManualServerAndToken() {
        let app = XCUIApplication()
        app.configureDemoLaunch([
            "HIBOSS_DEMO_ONBOARDING": "1", "HIBOSS_DEMO_CONNECT_DELAY_MS": "60000",
        ])
        app.launchArguments = ["-AppleLanguages", "(en)"]
        app.launchConfiguredDemo()

        let tokenPath = app.buttons["connect-use-boss-token"]
        XCTAssertTrue(tokenPath.appears(timeout: 5))
        tokenPath.tap()
        let serverField = app.textFields["server-url-field"]
        XCTAssertTrue(serverField.appears(timeout: 5))
        serverField.tap()
        serverField.typeText("https://a.example")
        let token = app.secureTextFields["boss-token-field"]
        token.tap()
        token.typeText("manual-fixture")
        let enteredToken = token.value as? String
        XCTAssertEqual(serverField.value as? String, "https://a.example")
        XCTAssertEqual(enteredToken?.count, "manual-fixture".count)
        app.buttons["Back"].tap()

        app.buttons["connect-enter-code"].tap()
        let pairingServer = app.textFields["pairing-server-field"]
        XCTAssertTrue(pairingServer.appears(timeout: 5))
        pairingServer.tap()
        pairingServer.typeText("https://b.example")
        let pairingCode = app.textFields["pairing-code-field"]
        pairingCode.tap()
        pairingCode.typeText("hb_pair_" + String(repeating: "a", count: 64) + "\n")
        let declinePasswordSave = app.buttons["Not Now"].firstMatch
        if declinePasswordSave.appears(timeout: 2) {
            declinePasswordSave.tap()
            if pairingCode.isHittable { pairingCode.typeText("\n") }
        }
        let cancel = app.buttons["connect-cancel-pairing"]
        XCTAssertTrue(cancel.appears(timeout: 5))
        cancel.tap()

        XCTAssertTrue(tokenPath.appears(timeout: 5))
        tokenPath.tap()
        XCTAssertEqual(serverField.value as? String, "https://a.example")
        XCTAssertEqual(token.value as? String, enteredToken)
    }
}
