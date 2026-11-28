// Project avatar and nickname flows with recent peer preview and full-list evidence.
// Exports ProjectIdentityUITests; depends on XCTest and offline demo inventory.

import XCTest

@MainActor
final class ProjectIdentityUITests: XCTestCase {
    func testLightSessionsAndPeers() { capture("Light") }
    func testDarkSessionsAndPeers() { capture("Dark") }
    func testChinesePeersAtAccessibilityTextSize() {
        continueAfterFailure = false
        let app = launch("Light", language: "zh-Hans", largeText: true)
        app.tabBars.buttons["会话"].tap()
        verifySessionTitle(app, label: "会话")
        shot(app, "zh-large-sessions")
        app.openAllMessages()
        shot(app, "zh-large-messages")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["activity-session-sess-deploy"].tap()
        app.openSessionDetails()
        let peers = app.descendants(matching: .any).matching(identifier: "project-peers").firstMatch
        for _ in 0..<8 where !peers.isHittable { app.swipeUp() }
        XCTAssertTrue(peers.appears(timeout: 10), app.debugDescription)
        peers.tap()
        let all = app.buttons["project-peers-show-all"]
        for _ in 0..<8 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.isHittable)
        all.tap()
        XCTAssertTrue(app.navigationBars["最近活跃的会话"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["prod-release · palm"].exists)
        shot(app, "zh-large-peers")
    }

    func testPeersAreAvailableFromSessionTitle() {
        let app = XCUIApplication()
        app.configureDemoLaunch(["HIBOSS_DEMO_PEERS": "1", "HIBOSS_DEMO_SESSION": "1"])
        app.launchArguments += ["-AppleLanguages", "(en)"]
        app.launchConfiguredDemo()
        let peers = app.staticTexts["project-peers"]
        XCTAssertTrue(app.buttons["session-title"].appears(timeout: 10))
        XCTAssertFalse(peers.exists)
        XCTAssertFalse(app.staticTexts["Conversation"].exists)
        app.openSessionDetails()
        XCTAssertTrue(peers.appears(timeout: 10))
    }

    private func verifySessionTitle(_ app: XCUIApplication, label: String) {
        let title = app.navigationBars[label].staticTexts[label]
        XCTAssertTrue(title.appears(timeout: 5))
        XCTAssertGreaterThanOrEqual(title.frame.height, 35, "Cold open retains the native large title")
        let duplicate = app.staticTexts.matching(NSPredicate(format: "label == %@", label))
            .allElementsBoundByIndex.filter {
                $0.frame.minY >= app.navigationBars.firstMatch.frame.maxY
                    && $0.frame.maxY < app.searchFields.firstMatch.frame.minY
            }
        XCTAssertTrue(duplicate.isEmpty, "Picker label must stay hidden")
    }

    private func capture(_ appearance: String) {
        continueAfterFailure = false
        var app = launch(appearance, peers: false)
        app.tabBars.buttons["Sessions"].tap()
        let session = app.buttons["activity-session-sess-deploy"]
        XCTAssertTrue(session.appears(timeout: 10))
        verifySessionTitle(app, label: "Sessions")
        XCTAssertTrue(session.label.contains("prod-release"))
        XCTAssertTrue(session.label.contains("prod-release / release/v2.4"), "v5 rows read project / branch")
        let payments = app.buttons["activity-session-sess-pay"]
        XCTAssertTrue(payments.label.contains("payments-hotfix"))
        XCTAssertTrue(payments.label.contains("fix/gateway-retry"))
        XCTAssertTrue(payments.label.contains("worker-payments"))
        shot(app, "\(appearance)-sessions")
        app.openAllMessages()
        shot(app, "\(appearance)-messages")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.terminate()
        app = launch(appearance)
        app.tabBars.buttons["Sessions"].tap()
        app.buttons["activity-session-sess-deploy"].tap()
        app.openSessionDetails()
        XCTAssertTrue(app.staticTexts["otter"].appears(timeout: 10))
        let peers = app.descendants(matching: .any).matching(identifier: "project-peers").firstMatch
        for _ in 0..<8 where !peers.isHittable { app.swipeUp() }
        XCTAssertTrue(peers.appears(timeout: 10), app.debugDescription)
        peers.tap()
        XCTAssertTrue(app.descendants(matching: .any)["project-peer-peer-1"]
            .appears(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["project-peer-peer-6"].exists)
        shot(app, "\(appearance)-session-peers")
        let all = app.buttons["project-peers-show-all"]
        for _ in 0..<8 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.isHittable)
        all.tap()
        XCTAssertTrue(app.navigationBars["Recent peers"].appears(timeout: 5))
        XCTAssertTrue(app.staticTexts["prod-release · fern"].exists)
        XCTAssertEqual(app.cells.count, 7)
        XCTAssertFalse(app.cells.staticTexts["prod-release · otter"].exists)
        shot(app, "\(appearance)-all-peers")
        app.terminate()
    }

    private func launch(_ appearance: String, language: String = "en", largeText: Bool = false, peers: Bool = true)
        -> XCUIApplication {
        let app = XCUIApplication()
        app.configureDemoLaunch(peers ? ["HIBOSS_DEMO_PEERS": "1"] : [:])
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleInterfaceStyle", appearance]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                    "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchConfiguredDemo()
        XCTAssertTrue(app.tabBars.firstMatch.appears(timeout: 10))
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        captureDemoScreenshot(app, name: "avatar-\(name)", test: self)
    }
}
