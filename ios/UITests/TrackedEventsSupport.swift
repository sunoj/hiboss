// Launch and navigation helpers for the tracked-events UI tests: a bot channel in configured demo
// mode, the (i) info sheet, list rows by template id and the alert's buttons.
// Exports TrackedEventsDriver. Dependencies: XCTest, DemoLaunchSupport.

import XCTest

@MainActor
struct TrackedEventsDriver {
    let app: XCUIApplication

    static func launch(_ variant: String, appearance: String = "Light", extra: [String: String] = [:]) -> TrackedEventsDriver {
        let app = XCUIApplication()
        var environment = extra
        environment["HIBOSS_DEMO_BOT"] = variant
        app.configureDemoLaunch(environment)
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleInterfaceStyle", appearance]
        app.launchConfiguredDemo()
        let driver = TrackedEventsDriver(app: app)
        XCTAssertTrue(driver.element("bot-channel").appears(timeout: 15))
        return driver
    }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    var infoButton: XCUIElement { app.buttons["channel-info-button"].firstMatch }
    var hint: XCUIElement { element("tracked-events-hint") }

    func openInfo() {
        XCTAssertTrue(infoButton.appears(timeout: 10))
        infoButton.tap()
        XCTAssertTrue(element("channel-info-sheet").appears(timeout: 5))
    }

    func row(_ templateID: String) -> XCUIElement { element("tracked-event-\(templateID)") }

    func open(_ templateID: String) {
        let row = row(templateID)
        XCTAssertTrue(row.appears(timeout: 5))
        row.tap()
    }

    func closeInfo() {
        app.buttons["channel-info-close"].firstMatch.tap()
        XCTAssertTrue(element("channel-info-sheet").disappears(timeout: 5))
    }

    /// Waits until `element`'s label contains `text`.
    func waitLabel(_ element: XCUIElement, contains text: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.label.contains(text) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
