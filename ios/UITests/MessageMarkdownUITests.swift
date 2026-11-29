// Verifies separate short titles and readable Markdown details in the native message view.
// Uses demo notification navigation; screenshots retain light/dark and large-text evidence.

import XCTest

@MainActor
final class MessageMarkdownUITests: XCTestCase {
    func testMarkdownBodyRendersBelowTheShortTitleInBothAppearances() {
        for appearance in ["Light", "Dark"] {
            let app = launch(appearance: appearance)
            XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
            XCTAssertEqual(app.staticTexts["message-question"].label, "House update")
            XCTAssertTrue(app.staticTexts["Result"].exists)
            XCTAssertTrue(app.staticTexts["First item"].exists)
            XCTAssertTrue(app.staticTexts["Second item"].exists)
            XCTAssertTrue(app.staticTexts["Verified details"].exists)
            XCTAssertTrue(app.staticTexts["let ready = true"].exists)
            XCTAssertFalse(app.staticTexts["## Result"].exists)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "message-markdown-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
    }

    func testCopyBlockShowsItsExactValueAndConfirmsTheCopy() {
        let app = launch(appearance: "Light")
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        let value = app.staticTexts["message.copyable.text"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        XCTAssertEqual(value.label, "hiboss setup --server https://staging.example.com")
        XCTAssertTrue(app.staticTexts["Staging server"].exists)
        let copy = app.buttons["message.copyable.copy"]
        XCTAssertEqual(copy.label, "Copy Staging server")
        copy.tap()
        XCTAssertEqual(copy.value as? String, "Copied")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "message-copy-block-copied"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHistoricalLongTitleKeepsItsFullTextInTheBodyAtLargeText() {
        let app = launch(appearance: "Light", longTitle: true)
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        XCTAssertEqual(app.staticTexts["message-question"].label.unicodeScalars.count, 144)
        let fullText = String(repeating: "Historical title ", count: 12)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", fullText)).firstMatch.exists)
        XCTAssertLessThanOrEqual(app.staticTexts["message-question"].frame.width, app.frame.width)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "message-markdown-historical-large"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testShortNotificationShowsItsTitleOnceAndKeepsMetadataOnDemand() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_NOTIFICATION_OPEN": "h1"])
        app.launchConfiguredDemo()
        let title = app.staticTexts["message-question"]
        XCTAssertTrue(title.appears(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", title.label)).count, 1)
        XCTAssertFalse(app.descendants(matching: .any)["decision-facts"].exists)
        XCTAssertTrue(app.staticTexts["release/v2.4"].exists)
        XCTAssertFalse(app.staticTexts["Priority"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "notification-title-only"
        shot.lifetime = .keepAlways
        add(shot)
        let details = app.descendants(matching: .button)["message-more-information"].firstMatch
        for _ in 0..<6 where !details.isHittable { app.swipeUp() }
        details.tap()
        XCTAssertTrue(app.staticTexts["Priority"].exists)
    }

    func testCompoundSessionTitleDoesNotRepeatBranchBelowNavigation() {
        let app = launch(appearance: "Dark")
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        XCTAssertTrue(app.navigationBars["house/fix/report"].exists)
        XCTAssertFalse(app.staticTexts["fix/report"].exists)
        XCTAssertTrue(app.staticTexts["Result"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "notification-compound-session"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(appearance: String, longTitle: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch([
            "HIBOSS_DEMO_MARKDOWN": "1", "HIBOSS_DEMO_NOTIFICATION_OPEN": "markdown-report",
            "HIBOSS_DEMO_LONG_TITLE": longTitle ? "1" : "0",
        ])
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-AppleInterfaceStyle", appearance]
        if longTitle {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                    "UICTContentSizeCategoryAccessibilityL"]
        }
        app.launchConfiguredDemo()
        return app
    }
}
