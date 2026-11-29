// The join-review seed scope: per server and boss token, never storing the token.
// Dependencies: XCTest, HibossKit ConnectionConfig, JoinReviewWindows.scope(for:).

import HibossKit
import XCTest
@testable import HibossIsland

final class JoinReviewScopeTests: XCTestCase {

    func testScopeSeparatesBossesOnOneServerWithoutStoringTheToken() throws {
        let server = try XCTUnwrap(URL(string: "https://one.example"))
        let first = JoinReviewWindows.scope(for: ConnectionConfig(serverURL: server, bossToken: "token-a"))
        let again = JoinReviewWindows.scope(for: ConnectionConfig(serverURL: server, bossToken: "token-a"))
        let other = JoinReviewWindows.scope(for: ConnectionConfig(serverURL: server, bossToken: "token-b"))
        XCTAssertEqual(first, again)
        XCTAssertNotEqual(first, other)
        XCTAssertFalse(first?.contains("token-a") ?? true)
        XCTAssertNil(JoinReviewWindows.scope(for: nil))
    }
}
