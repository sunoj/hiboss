// Regression coverage for option images across decision surfaces and settlement sources.
// Exports: OptionMediaUITests, with resolved detail and transcript screenshot attachments.
// Dependencies: XCTest, DemoLaunchSupport, DemoOptionMediaFixtures.

import XCTest

final class OptionMediaUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(state: String, route: [String: String], largeText: Bool = false) {
        app.configureDemoLaunch(route.merging(["HIBOSS_DEMO_OPTION_MEDIA": state]) { _, value in value })
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                    "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchConfiguredDemo()
    }

    func testResolvedDetailPreservesImagesAndZoom() {
        launch(state: "resolved", route: ["HIBOSS_DEMO_OPEN": "media-decision"])
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 10))
        assertImages()
        XCTAssertTrue(app.staticTexts["A calm opening beside the sea."].firstMatch.exists)
        assertSelection(option: "Coastal view", automatic: false)
        shot("resolved-detail")
        assertZoom(option: "Coastal view")
    }

    func testOptionImagePinchReportsZoomed() {
        launch(state: "pending", route: ["HIBOSS_DEMO_OPEN": "media-decision"])
        let thumbnail = app.buttons["Open image for Coastal view"]
        XCTAssertTrue(thumbnail.appears(timeout: 10))
        thumbnail.tap()
        let image = app.images.matching(NSPredicate(
            format: "identifier IN %@", ["media-viewer-image"]
        )).firstMatch
        XCTAssertTrue(image.appears(timeout: 20))
        image.pinch(withScale: 2, velocity: 1)
        let zoom = app.scrollViews.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "media-zoom-scroll"
        )).firstMatch
        XCTAssertEqual(zoom.value as? String, "Zoomed", "pinch must change the viewer zoom state")
    }

    func testResolvedSessionPreservesImagesAndZoom() {
        launch(state: "resolved", route: ["HIBOSS_DEMO_SESSION": "1"])
        assertImages()
        XCTAssertTrue(app.staticTexts["A calm opening beside the sea."].firstMatch.exists)
        assertSelection(option: "Coastal view", automatic: false)
        shot("resolved-session")
        assertZoom(option: "Mountain view")
    }

    func testResolvedImagesRemainReachableAtAccessibilityTextSize() {
        launch(state: "resolved", route: ["HIBOSS_DEMO_OPEN": "media-decision"], largeText: true)
        assertImages()
        XCTAssertTrue(app.staticTexts["A calm opening beside the sea."].firstMatch.exists)
        assertSelection(option: "Coastal view", automatic: false)
        let image = app.buttons["Open image for Coastal view"]
        for _ in 0..<6 where !image.isHittable { app.swipeUp() }
        XCTAssertTrue(image.isHittable)
        assertZoom(option: "Coastal view")
    }

    func testResolvedListPreservesImagesAndZoomWithoutOpeningDetail() {
        launch(state: "resolved", route: ["HIBOSS_DEMO_RESOLVED": "1"])
        XCTAssertTrue(app.navigationBars["Resolved"].appears(timeout: 10))
        assertImages()
        assertSelection(option: "Coastal view", automatic: false)
        assertZoom(option: "Coastal view")
        XCTAssertTrue(app.navigationBars["Resolved"].exists)
    }

    func testAutomaticImagesNeverClaimABossChoice() {
        for route in [["HIBOSS_DEMO_OPEN": "media-decision"],
                      ["HIBOSS_DEMO_SESSION": "1"], ["HIBOSS_DEMO_RESOLVED": "1"]] {
            launch(state: "automatic", route: route)
            assertImages()
            assertSelection(option: "Mountain view", automatic: true)
            XCTAssertFalse(app.staticTexts["Selected"].exists)
            app.terminate()
        }
    }

    func testPendingSessionImagesSurviveAnsweringInPlace() {
        launch(state: "pending", route: ["HIBOSS_DEMO_SESSION": "1"])
        assertImages()
        XCTAssertFalse(app.staticTexts["Selected"].exists)
        app.buttons["Mountain view"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["transcript-answer-media-decision"]
            .appears(timeout: 8))
        assertImages()
        assertSelection(option: "Mountain view", automatic: false)
        assertZoom(option: "Mountain view")
    }

    func testPendingTodayTicketOpensDetailWithBothOptionImages() {
        launch(state: "pending", route: [:])
        let question = app.buttons["home-message-media-decision"]
        XCTAssertTrue(question.appears(timeout: 10))
        assertImages()
        for option in ["Coastal view", "Mountain view"] {
            let thumbnail = app.buttons["Open image for \(option)"]
            let choice = app.buttons[option]
            XCTAssertTrue(thumbnail.isHittable)
            XCTAssertTrue(choice.isHittable)
            XCTAssertLessThanOrEqual(thumbnail.frame.maxY, choice.frame.minY)
        }
        shot("pending-today")
        app.buttons["Details"].tap()
        XCTAssertTrue(app.staticTexts["message-question"].appears(timeout: 8))
        assertImages()
        assertZoom(option: "Coastal view")
        assertZoom(option: "Mountain view")
    }

    func testFiveImageChoicesWrapAndStackAtAccessibilitySizes() {
        for large in [false, true] {
            launch(state: "five-images", route: ["HIBOSS_DEMO_OPEN": "media-decision"], largeText: large)
            let first = app.buttons["Open image for Coastal view"]
            let second = app.buttons["Open image for Mountain view"]
            let third = app.buttons["Open image for Forest view"]
            XCTAssertTrue(first.appears(timeout: 10))
            XCTAssertTrue(third.exists)
            if large {
                XCTAssertGreaterThan(second.frame.minY, first.frame.maxY)
            } else {
                XCTAssertEqual(first.frame.midX, third.frame.midX, accuracy: 3)
                XCTAssertGreaterThan(second.frame.minX, first.frame.minX)
                XCTAssertGreaterThan(third.frame.minY, first.frame.maxY)
                shot("five-image-choices")
            }
            let last = app.buttons["Open image for City view"]
            for _ in 0..<10 where !last.isHittable { app.swipeUp() }
            XCTAssertTrue(last.isHittable)
            last.tap()
            XCTAssertTrue(app.buttons["media-viewer-close"].appears(timeout: 5))
            app.terminate()
        }
    }

    private func assertImages() {
        for option in ["Coastal view", "Mountain view"] {
            XCTAssertTrue(app.buttons["Open image for \(option)"].appears(timeout: 10),
                          "option media must remain visible")
        }
    }

    private func assertSelection(option: String, automatic: Bool) {
        let image = app.buttons["Open image for \(option)"]
        XCTAssertEqual(image.value as? String, automatic ? "Auto-selected" : "Selected")
        let other = option == "Coastal view" ? "Mountain view" : "Coastal view"
        XCTAssertNotEqual(app.buttons["Open image for \(other)"].value as? String,
                          automatic ? "Auto-selected" : "Selected")
    }

    private func assertZoom(option: String) {
        app.buttons["Open image for \(option)"].tap()
        XCTAssertTrue(app.buttons["media-viewer-close"].appears(timeout: 5))
        XCTAssertTrue(app.images["media-viewer-image"].appears(timeout: 20))
        assertMediaPinchZoom(app)
        app.buttons["media-viewer-close"].tap()
        XCTAssertTrue(app.images["media-viewer-image"].disappears(timeout: 5))
    }

    /// Waits until each tile has settled on a loaded image: its open button exists and
    /// neither the loading indicator nor the retry button (shown on failure or a stall)
    /// remains. The thumbnail itself is decorative under the button, so it is not always
    /// exposed as a separate image element.
    private func shot(_ name: String) {
        for option in ["Coastal view", "Mountain view"] {
            XCTAssertTrue(app.buttons["Open image for \(option)"].appears(timeout: 10))
            XCTAssertFalse(app.buttons["option-media-retry-\(option)"].exists, "image failed or stalled")
        }
        let loading = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Loading image…"))
        XCTAssertTrue(loading.firstMatch.disappears(timeout: 20), "an image never finished loading")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
