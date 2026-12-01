// Settings > Sign in a Mac in demo mode: a scanned request is reviewed, approved and its code shown;
// a code for another server is refused. HIBOSS_DEMO_SIGNIN_SCAN stands in for the camera.
// Exports: MacSigninUITests. Dependencies: XCTest, DemoLaunchSupport.

import XCTest

final class MacSigninUITests: XCTestCase {
    private var app: XCUIApplication!
    private let requestID = String(repeating: "ab", count: 16)

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(scanning server: String) {
        let link = "hiboss://signin?server=\(server)&request=\(requestID)"
        app.configureDemoLaunch(["HIBOSS_DEMO_SIGNIN_SCAN": link])
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        let settings = app.buttons["today-settings"]
        XCTAssertTrue(settings.appears(timeout: 10))
        settings.tap()
        app.buttons["settings-devices"].tap()
        let row = app.buttons["Sign in a Mac"].firstMatch
        XCTAssertTrue(row.appears(timeout: 5))
        row.tap()
    }

    /// The Mac's code scanned with the Camera opens the app on Sign in a Mac, not Today.
    func testCameraLinkOpensSignInAMacWithTheRequest() throws {
        app.configureDemoLaunch([:])
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchConfiguredDemo()
        XCTAssertTrue(app.buttons["today-settings"].appears(timeout: 10))
        let link = "hiboss://signin?server=https%3A%2F%2Fhiboss.example.com&request=\(requestID)"
        app.open(try XCTUnwrap(URL(string: link)))
        XCTAssertTrue(app.navigationBars["Sign in a Mac"].appears(timeout: 10))
        XCTAssertTrue(app.staticTexts["Calls itself, Studio MacBook Pro"].appears(timeout: 5), "the review names the Mac")
    }

    func testApprovedRequestShowsTheCodeUntilDone() {
        launch(scanning: "https%3A%2F%2Fhiboss.example.com")
        // LabeledContent reads as one element: "Calls itself, Studio MacBook Pro".
        XCTAssertTrue(app.staticTexts["Calls itself, Studio MacBook Pro"].appears(timeout: 5), "the review names the Mac")
        XCTAssertTrue(app.staticTexts["Location, NL · Amsterdam"].exists, "the review shows where the request came from")
        let bar = app.navigationBars["Sign in a Mac"]
        let back = bar.buttons.matching(NSPredicate(
            format: "identifier == 'BackButton' OR label IN {'Settings', 'Devices', 'Back'}"))
        XCTAssertGreaterThan(back.count, 0, "the review can still be left")
        app.buttons["mac-signin.approve"].tap()

        let code = app.staticTexts["mac-signin.code"]
        XCTAssertTrue(code.appears(timeout: 5))
        XCTAssertEqual(code.label, "Sign-in code 3 0 6 1 4 2", "VoiceOver reads the digits one by one")
        XCTAssertTrue(app.staticTexts["Type this code on your Mac"].exists)
        XCTAssertTrue(app.staticTexts["A Mac calling itself “Studio MacBook Pro”"].exists, "the label is quoted as a claim")
        let warning = app.descendants(matching: .any)["mac-signin.warning"]
        XCTAssertTrue(warning.exists)
        XCTAssertTrue(warning.label.contains("Never read it out or send it to anyone"), warning.label)
        // Scoped to this screen's bar: Today's toolbar keeps its own "Settings" button under the sheet.
        XCTAssertTrue(bar.exists)
        XCTAssertEqual(back.count, 0, "Back would drop the code; only Done leaves")

        app.buttons["mac-signin.done"].tap()
        XCTAssertTrue(app.buttons["Sign in a Mac"].appears(timeout: 5), "Done returns to Settings")
    }

    func testCodeForAnotherServerIsRefused() {
        launch(scanning: "https%3A%2F%2Fother.example")
        let rejection = app.staticTexts["This Mac is signing in to a different server: other.example"]
        XCTAssertTrue(rejection.appears(timeout: 5))
        XCTAssertFalse(app.buttons["mac-signin.approve"].exists)
    }
}
