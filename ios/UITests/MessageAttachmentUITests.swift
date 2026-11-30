// Attachment coverage across message detail, Today and ordinary/decision transcript bubbles.
// Exports: MessageAttachmentUITests, including retained detail screenshot evidence.
// Dependencies: XCTest, DemoLaunchSupport and bundled DemoMessageAttachments fixtures.

import XCTest

final class MessageAttachmentUITests: XCTestCase {
    func testMarkdownAttachmentPreviewInLightAppearance() { assertMarkdownPreview("Light") }
    func testMarkdownAttachmentPreviewInDarkAppearance() { assertMarkdownPreview("Dark") }

    func testMultilineMarkdownTableRowsDoNotOverlapInBothAppearances() {
        for appearance in ["Light", "Dark"] {
            assertMultilineTable(appearance)
        }
    }

    func testMultilineMarkdownTableRowsDoNotOverlapAtLargeText() {
        assertMultilineTable("Light", sizeCategory: "UICTContentSizeCategoryAccessibilityL")
    }

    private func assertMultilineTable(_ appearance: String,
                                      sizeCategory: String = "UICTContentSizeCategoryL") {
        if app.state != .notRunning { app.terminate() }
        launch(["HIBOSS_DEMO_OPEN": "attachment-file"], fixture: "markdown-multiline",
               appearance: appearance, sizeCategory: sizeCategory)
        let preview = app.buttons["message-attachment-markdown-preview"]
        XCTAssertTrue(preview.appears(timeout: 5))
        preview.tap()
        XCTAssertTrue(app.staticTexts["Table layout report"].appears(timeout: 5))
        let table = app.descendants(matching: .any)["message.attachment.markdown.table"]
        table.swipeLeft(velocity: .slow)
        let rows = ["Client response is interpreted", "Recorded refresh threshold",
                    "Passive connection state"].map { prefix in
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        for row in rows { XCTAssertTrue(row.exists) }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "markdown-multiline-\(appearance)-\(sizeCategory)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertGreaterThan(rows[0].frame.height, 44)
        XCTAssertGreaterThanOrEqual(rows[1].frame.minY, rows[0].frame.maxY + 8)
        XCTAssertGreaterThanOrEqual(rows[2].frame.minY, rows[1].frame.maxY + 8)
    }

    private func assertMarkdownPreview(_ appearance: String) {
        launch(["HIBOSS_DEMO_OPEN": "attachment-file"], fixture: "markdown", appearance: appearance)
        let file = app.descendants(matching: .any)["message-attachment-file"]
        XCTAssertTrue(file.appears(timeout: 10))
        let preview = app.buttons["message-attachment-markdown-preview"]
        XCTAssertTrue(preview.appears(timeout: 5))
        guard preview.exists else { return }
        preview.tap()
        XCTAssertTrue(app.navigationBars["release-notes.md"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["Release notes"].exists)
        XCTAssertTrue(app.staticTexts["Alpha"].exists)
        XCTAssertTrue(app.staticTexts["345"].exists)
        XCTAssertTrue(app.staticTexts["swift test"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "markdown-preview-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["message-attachment-file"].appears(timeout: 5))
    }

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ route: [String: String], delay: String = "", fixture: String = "1",
                        appearance: String = "Light", sizeCategory: String = "UICTContentSizeCategoryL") {
        app.configureDemoLaunch(route.merging([
            "HIBOSS_DEMO_ATTACHMENTS": fixture, "HIBOSS_DEMO_MEDIA_DELAY_MS": delay,
        ]) { _, new in new })
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", appearance,
                               "-UIPreferredContentSizeCategoryName", sizeCategory]
        app.launchConfiguredDemo()
    }

    func testDetailImageLoadsAndOpensFullScreen() {
        launch(["HIBOSS_DEMO_OPEN": "attachment-image"])
        let thumbnail = app.buttons["message-attachment-open"]
        XCTAssertTrue(thumbnail.appears(timeout: 15))
        let loading = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Loading image…")).firstMatch
        XCTAssertTrue(loading.disappears(timeout: 15))
        XCTAssertFalse(app.buttons["message-attachment-retry"].exists)
        XCTAssertGreaterThan(thumbnail.frame.height, 44)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "en-message-detail-attachment"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        assertViewer(app.buttons["message-attachment-open"])
        XCTAssertTrue(app.staticTexts["message-question"].exists)
    }

    func testFileDetailShowsFilenameAndURLLink() {
        launch(["HIBOSS_DEMO_OPEN": "attachment-file"])
        let file = app.descendants(matching: .any)["message-attachment-file"]
        XCTAssertTrue(file.appears(timeout: 10))
        XCTAssertEqual(file.label, "release-notes.pdf")
        XCTAssertTrue(file.isHittable)
        XCTAssertGreaterThanOrEqual(file.frame.height, 44)
        file.tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
            .wait(for: .runningForeground, timeout: 10))
    }

    func testTranscriptOrdinaryAndDecisionAttachmentsOpenViewer() {
        launch(["HIBOSS_DEMO_SESSION": "1"])
        let ordinary = app.descendants(matching: .any)["thread-attachment-file"]
        XCTAssertTrue(ordinary.appears(timeout: 10))
        for _ in 0..<4 where !ordinary.isHittable { app.swipeUp() }
        assertViewer(ordinary.buttons["message-attachment-open"])
        let decision = app.descendants(matching: .any)["transcript-decision-attachment-decision"]
        XCTAssertTrue(decision.exists)
        let details = decision.buttons["Details"]
        app.revealSessionControl(details)
        details.tap()
        assertViewer(decision.buttons["message-attachment-open"])
        let collapse = decision.buttons["Hide details"]
        app.revealSessionControl(collapse)
        collapse.tap()
        XCTAssertTrue(app.descendants(matching: .any)["message-attachment-file"].exists)
    }

    func testHomeFullBodyIncludesAttachment() {
        launch([:])
        let ticket = app.descendants(matching: .any)["transcript-decision-attachment-decision"].firstMatch
        let decision = ticket.buttons["home-message-attachment-decision"]
        XCTAssertTrue(decision.appears(timeout: 10), "Today presents the attachment decision ticket")
        XCTAssertTrue(decision.isHittable)
        XCTAssertEqual(ticket.buttons.matching(identifier: "message-attachment-open").count, 1)
        decision.tap()
        let question = app.staticTexts["message-question"]
        XCTAssertTrue(question.appears(timeout: 5))
        XCTAssertEqual(question.label, "Approve the release banner?")
        let attachment = app.buttons["message-attachment-open"]
        XCTAssertTrue(attachment.appears(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "message-attachment-open").count, 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "today-decision-detail-attachment"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        assertViewer(attachment)
        XCTAssertTrue(question.isHittable)
        app.navigationBars.buttons["BackButton"].tap()
        XCTAssertTrue(decision.appears(timeout: 5))
        XCTAssertTrue(decision.isHittable)
    }

    func testSlowImageOffersRetryAndViewerRemainsDismissible() {
        launch(["HIBOSS_DEMO_OPEN": "attachment-image"], delay: "60000")
        let retry = app.buttons["message-attachment-retry"]
        XCTAssertTrue(retry.appears(timeout: 15))
        XCTAssertEqual(retry.value as? String, "Image is still loading")
        retry.tap()
        XCTAssertTrue(retry.disappears(timeout: 3))
        app.buttons["message-attachment-open"].tap()
        XCTAssertTrue(app.buttons["Close"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["Loading image…"].appears(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 5))
    }

    func testFailedImageOffersLocalRetryAndDismissibleViewer() {
        launch(["HIBOSS_DEMO_OPEN": "attachment-image"], fixture: "failure")
        let retry = app.buttons["message-attachment-retry"]
        XCTAssertTrue(retry.appears(timeout: 15))
        XCTAssertEqual(retry.value as? String, "Image unavailable")
        retry.tap()
        XCTAssertTrue(retry.appears(timeout: 15))
        app.buttons["message-attachment-open"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.15)).tap()
        XCTAssertTrue(app.buttons["Close"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["Image unavailable"].appears(timeout: 15))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 5))
    }

    private func revealPreview(_ button: XCUIElement, in transcript: XCUIElement) {
        let viewport = transcript.frame
        for _ in 0..<22 {
            let point = button.frame.midY
            if button.isHittable, point >= viewport.minY + 8, point <= viewport.maxY - 8 { return }
            let direction: CGFloat = point < viewport.midY ? 0.25 : -0.25
            let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + direction))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    private func assertViewer(_ button: XCUIElement) {
        XCTAssertTrue(button.appears(timeout: 15))
        let transcript = app.scrollViews["session-transcript"].firstMatch
        if transcript.exists {
            revealPreview(button, in: transcript)
        } else {
            for _ in 0..<8 where !button.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(button.isHittable)
        button.tap()
        XCTAssertTrue(app.buttons["Close"].appears(timeout: 5))
        XCTAssertGreaterThanOrEqual(app.buttons["Close"].frame.height, 44)
        XCTAssertTrue(app.images["release-banner.png"].appears(timeout: 15))
        assertMediaPinchZoom(app)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Close"].disappears(timeout: 5))
    }
}
