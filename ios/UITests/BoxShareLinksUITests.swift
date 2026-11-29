// Exercises public-link creation, its one-time URL and revocation over the normal Box detail route.
// Depends on offline demo items and the native confirmation dialog.

import XCTest

final class BoxShareLinksUITests: XCTestCase {
    @MainActor func testCreateReopenAndRevokePublicLink() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_TAB": "box"])
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let reference = app.buttons["box-item-demo-agent-text"]
        XCTAssertTrue(reference.appears(timeout: 10))
        app.revealBoxTile(reference)
        reference.tap()
        let manage = app.buttons["box-public-links"]
        XCTAssertTrue(manage.appears(timeout: 5))
        manage.tap()
        let create = app.buttons["box-share-create"]
        XCTAssertTrue(create.appears(timeout: 5))
        create.tap()
        let url = app.staticTexts["box-share-url"]
        XCTAssertTrue(url.appears(timeout: 5))
        captureDemoScreenshot(app, name: "box-created-link", test: self)
        let issuedURL = url.label
        XCTAssertTrue(issuedURL.hasPrefix("https://example.invalid/s/"))
        app.buttons["Close"].firstMatch.tap()
        manage.tap()
        let revoke = app.buttons["Revoke link"]
        XCTAssertTrue(revoke.appears(timeout: 5))
        XCTAssertEqual(url.label, issuedURL)
        revoke.tap()
        app.buttons.matching(identifier: "Revoke link").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(revoke.disappears(timeout: 5))
    }
}
