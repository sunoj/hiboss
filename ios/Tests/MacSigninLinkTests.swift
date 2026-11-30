// Covers opening the app with a Mac's sign-in QR link: it routes to Sign in a Mac, once.
// Exports: MacSigninLinkTests.
// Dependencies: XCTest and the HiBoss app target's AppRouter.

import Foundation
import XCTest
@testable import HiBoss

@MainActor
final class MacSigninLinkTests: XCTestCase {
    override func tearDown() async throws {
        _ = AppRouter.shared.takeMacSignin()
    }

    /// Scanning the Mac's code with the Camera opened the app on Today and dropped the link.
    func testSigninLinkRoutesToSignInAMacExactlyOnce() throws {
        let url = try XCTUnwrap(URL(string: "hiboss://signin?server=https%3A%2F%2Fhiboss.example&request=" + String(repeating: "c3", count: 16)))
        XCTAssertTrue(AppRouter.shared.open(url: url))
        XCTAssertEqual(AppRouter.shared.takeMacSignin()?.link, url.absoluteString)
        XCTAssertNil(AppRouter.shared.takeMacSignin(), "a link opens Sign in a Mac once")
    }

    func testOtherLinksAreNotTakenForSignin() throws {
        for raw in ["hiboss://pair?server=https%3A%2F%2Fhiboss.example&code=hb_pair_x", "https://hiboss.org/signin",
                    "hiboss://signin?server=https%3A%2F%2Fhiboss.example&request=not-a-request-id"] {
            XCTAssertFalse(AppRouter.shared.open(url: try XCTUnwrap(URL(string: raw))), raw)
        }
        XCTAssertNil(AppRouter.shared.takeMacSignin())
    }
}
