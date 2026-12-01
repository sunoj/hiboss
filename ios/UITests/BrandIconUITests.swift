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
}
