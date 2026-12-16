// Verifies Today decisions retain context, timeout authority, and reachable native answers.
// Exports: HomeSimplificationUITests with matched English and Chinese Home screenshots.
// Dependencies: XCTest, DemoLaunchSupport; baseline heights from the iPhone 17 main screenshot.

import XCTest

@MainActor
final class HomeSimplificationUITests: XCTestCase {
    func testDisconnectedHomeOffersSettingsWithoutAnInertRetry() {
        let app = launchRecoveryState("disconnected")
        XCTAssertTrue(app.staticTexts["Not connected"].firstMatch.appears(timeout: 5))
        XCTAssertEqual(app.staticTexts["home-connection-status"].label, "Not connected")
        XCTAssertFalse(app.staticTexts["Checking coverage"].exists)
        XCTAssertFalse(app.buttons["pending-retry"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
        keepRecoveryScreenshot(app, "en-home-disconnected")
        let settings = recoverySettings(app)
        XCTAssertTrue(settings.isHittable)
        XCTAssertGreaterThanOrEqual(settings.frame.height, 44)
        settings.tap()
        XCTAssertTrue(app.buttons["settings-connection"].appears(timeout: 5))
    }

    func testFailedHomeNamesTheCauseAndKeepsLoadedResultsAboveTheFold() {
        let app = launchRecoveryState("failed")
        let status = app.staticTexts["home-connection-status"]
        XCTAssertEqual(status.label, "Can’t reach HiBoss")
        XCTAssertFalse(app.staticTexts["Checking coverage"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
        let retry = app.buttons["pending-retry"]
        XCTAssertTrue(retry.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        let delivered = app.staticTexts["Delivered"]
        XCTAssertTrue(delivered.appears(timeout: 5))
        XCTAssertTrue(delivered.isHittable,
                      "a terminal error must not displace real results with placeholders")
        XCTAssertLessThan(delivered.frame.maxY, app.tabBars.firstMatch.frame.minY)
        keepRecoveryScreenshot(app, "en-home-failed")
    }

    func testOptionReplySucceedsWhileMessageStreamIsDown() {
        let app = launchWithFailedMessageStream()
        app.buttons["Coarse grid"].tap()
        let receipt = app.descendants(matching: .any)["today-ticket-attribution"].firstMatch
        XCTAssertTrue(receipt.appears(timeout: 5))
        XCTAssertEqual(receipt.label, "Reply sent.")
        XCTAssertEqual(app.staticTexts["home-connection-status"].label, "Can’t reach HiBoss")
    }

    func testOptionReplyFailureIsReportedAfterTapAndLeavesChoiceEnabled() {
        let app = launchWithFailedMessageStream(["HIBOSS_DEMO_REPLY_FAILS": "1"])
        let choice = app.buttons["Coarse grid"]
        choice.tap()
        let alert = app.alerts["Heads up"]
        XCTAssertTrue(alert.appears(timeout: 5))
        XCTAssertTrue(alert.staticTexts["Couldn't send your reply — check your connection."].exists)
        keepRecoveryScreenshot(app, "en-home-failed-option-reply")
        alert.buttons["OK"].tap()
        XCTAssertTrue(choice.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["today-ticket-resolved"].exists)
    }

    func testTextAskReplyButtonCanSendWhileMessageStreamIsDown() {
        let app = launchWithFailedMessageStream(["HIBOSS_DEMO_TEXT_ASK": "1"], control: "Reply…")
        keepRecoveryScreenshot(app, "en-home-text-ask-without-message-stream")
        app.buttons["Reply…"].tap()
        let draft = app.textFields["message-reply-draft"]
        XCTAssertTrue(draft.appears(timeout: 5))
        draft.tap()
        draft.typeText("Use staging")
        let send = app.buttons["Send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.staticTexts["reply-confirmation"].appears(timeout: 5))
        XCTAssertTrue(app.buttons["home-message-demo-text-ask"].disappears(timeout: 5))
        XCTAssertEqual(app.staticTexts["home-connection-status"].label, "Can’t reach HiBoss")
    }

    func testConnectingHomeNamesTheConnectionWait() {
        let app = launchRecoveryState("connecting")
        XCTAssertTrue(app.staticTexts["Connecting…"].firstMatch.appears(timeout: 5))
        XCTAssertFalse(app.staticTexts["Checking coverage"].exists)
        XCTAssertFalse(app.staticTexts["Nothing needs you"].exists)
        keepRecoveryScreenshot(app, "en-home-connecting")
    }

    func testRecoveryRemainsReachableAtLargeTextInBothLanguagesAndAppearances() {
        for language in ["en", "zh-Hans"] {
            for appearance in ["Light", "Dark"] {
                let app = launchRecoveryState("failed", language: language, appearance: appearance,
                                              largeText: true)
                let chinese = language == "zh-Hans"
                let status = app.staticTexts["home-connection-status"]
                XCTAssertEqual(status.label, chinese ? "无法连接 HiBoss" : "Can’t reach HiBoss")
                let retry = app.buttons["pending-retry"]
                XCTAssertTrue(retry.isHittable)
                XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
                let settings = app.buttons["today-settings"]
                XCTAssertTrue(settings.isHittable)
                XCTAssertGreaterThanOrEqual(settings.frame.height, 44)
                XCTAssertLessThan(settings.frame.maxY, app.tabBars.firstMatch.frame.minY)
                XCTAssertFalse(app.staticTexts[chinese ? "没有需要你处理的事" : "Nothing needs you"].exists)
                keepRecoveryScreenshot(app, "\(chinese ? "zh" : "en")-home-failed-ax-\(appearance)")
                settings.tap()
                XCTAssertTrue(app.buttons["settings-connection"].appears(timeout: 5))
                app.terminate()
            }
        }
    }

    private func launchRecoveryState(
        _ state: String, language: String = "en", appearance: String = "Light", largeText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_EMPTY": "1", "HIBOSS_DEMO_CONNECTION": state])
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale",
                               language == "en" ? "en_US" : "zh_CN", "-AppleInterfaceStyle", appearance]
        if largeText {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
            ]
        }
        app.launchConfiguredDemo()
        XCTAssertTrue(app.staticTexts["home-connection-status"].appears(timeout: 5))
        return app
    }

    private func launchWithFailedMessageStream(
        _ extra: [String: String] = [:], control: String = "Coarse grid"
    ) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.configureDemoLaunch([
            "HIBOSS_DEMO_CONNECTION": "failed", "HIBOSS_DEMO_STABLE_DEADLINES": "1"
        ].merging(extra) { $1 })
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let status = app.staticTexts["home-connection-status"]
        XCTAssertTrue(status.appears(timeout: 5))
        XCTAssertEqual(status.label, "Can’t reach HiBoss")
        let answer = app.buttons[control]
        XCTAssertTrue(answer.appears(timeout: 5))
        XCTAssertTrue(answer.isEnabled, "message-stream health must not block answering")
        return app
    }

    private func recoverySettings(_ app: XCUIApplication, language: String = "en") -> XCUIElement {
        app.scrollViews.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@",
                        language == "en" ? "Settings" : "设置", "today-settings")
        ).firstMatch
    }

    private func keepRecoveryScreenshot(_ app: XCUIApplication, _ name: String) {
        retainScreenshot(app.screenshot(), named: name)
    }

    func testEmptyHomeRetainsReadableAllClear() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_EMPTY": "1"])
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchConfiguredDemo()
        let message = app.staticTexts["没有需要你处理的事"]
        XCTAssertTrue(message.appears(timeout: 10))
        XCTAssertTrue(message.isHittable)
        retainScreenshot(app.screenshot(), named: (ProcessInfo.processInfo.environment["UX_TOUR_PREFIX"] ?? "") + "zh-empty-home")
    }

    func testRequestsRemainAnswerableWithContextAndTimeoutAuthority() {
        for language in ["en", "zh-Hans"] {
            let app = XCUIApplication()
            app.configureDemoLaunch()
            app.launchArguments = [
                "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL",
            ]
            app.launchConfiguredDemo()
            let first = app.buttons["home-message-c5"]
            XCTAssertTrue(first.appears(timeout: 10))
            let english = language == "en"
            let (approve, reject) = english ? ("Approve", "Reject") : ("批准", "拒绝")
            XCTAssertTrue(app.buttons[english ? "Coarse grid" : "粗网格"].isHittable)
            XCTAssertTrue(app.buttons[english ? "Fine grid" : "细网格"].isHittable)
            let timing = app.descendants(matching: .any)["decision-timing-c5"].firstMatch
            XCTAssertTrue(timing.label.contains(language == "en" ? "This is not an approval" : "这不代表批准"))
            // The next ticket stays answerable in the deck and opens its detail.
            first.swipeLeft()
            let row = app.buttons["home-message-c1"]
            XCTAssertTrue(row.appears(timeout: 5))
            row.tap()
            for _ in 0..<8 where !app.buttons[reject].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons[approve].isHittable)
            XCTAssertTrue(app.buttons[reject].isHittable)
            for option in [approve, reject] {
                XCTAssertGreaterThanOrEqual(app.buttons[option].frame.height, 44)
            }
            retainScreenshot(app.screenshot(), named: "\(language)-today-decisions")
            app.terminate()
        }
    }
}
