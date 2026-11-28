// End-to-end coverage for the brand artwork shown during onboarding.
// Exports: BrandIconUITests, preventing the placeholder lettermark from returning.
// Dependencies: XCTest and the onboarding preview launch environment.

import XCTest

final class BrandIconUITests: XCTestCase {
    func testOnboardingUsesTheMacStyleBrandIcon() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_ONBOARDING": "1"])
        app.launchConfiguredDemo()

        XCTAssertTrue(app.images["hiboss-brand-icon"].appears(timeout: 5))
        XCTAssertFalse(app.staticTexts["h"].exists)
    }

    func testScannedPairingCodePrefillsServerURLBeforeRedemption() throws {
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
        XCTAssertNotNil(enteredToken)
        app.buttons["Back"].tap()

        try app.open(XCTUnwrap(URL(string: Self.pairingPayload)))
        let pairingServer = app.textFields["pairing-server-field"]
        XCTAssertTrue(pairingServer.appears(timeout: 5))
        XCTAssertEqual(pairingServer.value as? String, "https://b.example")
        app.buttons["pairing-code-submit"].tap()
        let cancel = app.buttons["connect-cancel-pairing"]
        XCTAssertTrue(cancel.appears(timeout: 5))
        cancel.tap()

        XCTAssertTrue(tokenPath.appears(timeout: 5))
        tokenPath.tap()
        XCTAssertEqual(serverField.value as? String, "https://a.example")
        XCTAssertEqual(token.value as? String, enteredToken)
    }

    private static let pairingPayload =
        "hiboss://pair?server=https%3A%2F%2Fb.example&code=hb_pair_" +
        String(repeating: "a", count: 64)
}
