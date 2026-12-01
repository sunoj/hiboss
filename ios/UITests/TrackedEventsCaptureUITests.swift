// Full-window light and dark captures of the tracked-events screens for review: the channel info
// sheet, a suggestion read as sentences, the edit form with its pinned preview, the title parts,
// a template's detail and the quiet hint in the channel. Screenshot capture only.
// Exports TrackedEventsCaptureUITests. Dependencies: XCTest, TrackedEventsDriver, DemoLaunchSupport.

import XCTest

@MainActor
final class TrackedEventsCaptureUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testCaptureTrackedEventScreens() {
        for appearance in ["Light", "Dark"] {
            captureDeployScreens(appearance)
            captureHint(appearance)
        }
    }

    private func captureDeployScreens(_ appearance: String) {
        let driver = TrackedEventsDriver.launch("deploy", appearance: appearance)
        driver.openInfo()
        XCTAssertTrue(driver.row("tpl-health").appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-info-sheet-\(appearance)", test: self)
        driver.open("tpl-rollbacks")
        XCTAssertTrue(driver.element("template-sentences").appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-proposal-\(appearance)", test: self)
        driver.app.navigationBars.buttons.element(boundBy: 0).tap()
        driver.open("tpl-deploys")
        XCTAssertTrue(driver.element("template-status").appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-detail-\(appearance)", test: self)
        driver.app.buttons["template-turn-off"].tap()
        XCTAssertTrue(driver.app.alerts.firstMatch.appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-turn-off-\(appearance)", test: self)
        driver.app.alerts.buttons["Cancel"].tap()
        driver.app.buttons["template-detail-edit"].tap()
        XCTAssertTrue(driver.app.textFields["template-name"].appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-edit-form-\(appearance)", test: self)
        let parts = driver.element("template-title-parts")
        for _ in 0..<6 where !parts.isHittable { driver.app.swipeUp() }
        parts.tap()
        let bar = driver.element("title-separator-|")
        XCTAssertTrue(bar.appears(timeout: 5))
        bar.tap()
        XCTAssertTrue(driver.element("title-part-3").appears(timeout: 5))
        captureDemoScreenshot(driver.app, name: "tracked-title-parts-\(appearance)", test: self)
        driver.app.terminate()
    }

    private func captureHint(_ appearance: String) {
        let driver = TrackedEventsDriver.launch("billing", appearance: appearance)
        XCTAssertTrue(driver.hint.appears(timeout: 10))
        captureDemoScreenshot(driver.app, name: "tracked-hint-\(appearance)", test: self)
        driver.app.terminate()
    }
}
