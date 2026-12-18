// Watch messages: what a tapped notification or Live Activity opens, and the iPhone's whole copy.

import HibossKit
import UserNotifications
import XCTest
@testable import HiBoss

@MainActor
final class WatchMessageTests: XCTestCase {
    private let tapped = Date(timeIntervalSince1970: 1_800_000_000)

    func testATappedMessageOpensWithThePushSnapshot() throws {
        let content = notification(userInfo: [
            "messageId": "msg-1",
            "message": ["body": "Backup finished", "agent_name": "claude", "session_label": "ops/main",
                        "metadata": ["content": "**3** databases verified"]],
        ])
        let opening = try XCTUnwrap(WatchOpening.notification(
            content, action: UNNotificationDefaultActionIdentifier, date: tapped))
        XCTAssertEqual(opening.messageID, "msg-1")
        XCTAssertNil(opening.choice)
        XCTAssertEqual(opening.seed, WatchMessage(
            id: "msg-1", title: "Backup finished", content: "**3** databases verified",
            origin: "claude · ops/main", sentAt: tapped, complete: true))
    }

    /// A private push, or one too large for its snapshot: the alert's shortened text, marked partial.
    func testWithoutASnapshotTheAlertTextIsAPartialSeed() throws {
        let content = notification(userInfo: ["messageId": "msg-2"], title: "HiBoss", body: "New message from claude")
        let seed = try XCTUnwrap(WatchOpening.notification(
            content, action: UNNotificationDefaultActionIdentifier, date: tapped)?.seed)
        XCTAssertEqual(seed.title, "New message from claude")
        XCTAssertEqual(seed.origin, "HiBoss")
        XCTAssertFalse(seed.complete)
    }

    /// Approve on the Watch opens the confirm sheet on the first option; it never sends.
    func testApproveNamesTheFirstOptionOnly() {
        let content = notification(userInfo: ["messageId": "d-1", "options": ["Ship", "Hold"]])
        XCTAssertEqual(WatchOpening.notification(content, action: WatchOpening.approveAction, date: tapped)?.choice,
                       "Ship")
        XCTAssertNil(WatchOpening.notification(content, action: UNNotificationDismissActionIdentifier, date: tapped))
        XCTAssertNil(WatchOpening.notification(notification(userInfo: [:]),
                                               action: UNNotificationDefaultActionIdentifier, date: tapped))
    }

    func testTheLiveActivityLinkOpensItsDecision() {
        XCTAssertEqual(WatchOpening.link(DecisionActivityRoute.url(for: "d-9"))?.messageID, "d-9")
        XCTAssertNil(WatchOpening.link(URL(string: "hiboss://panel?id=p-1")!))
    }

    func testTheIPhoneSendsTheWholeMessageClipped() async throws {
        let long = String(repeating: "a", count: WatchWire.contentLimit + 10)
        let core = WatchBridgeCore(submit: { _, _ in nil }, fetch: { [] }, load: { id in
            HistoryMessage(
                id: id, body: "Backup finished", agentName: "claude", direction: "agent_to_boss",
                status: "delivered", priority: "normal", metadata: MessageMetadata(options: [], content: long),
                createdAt: self.tapped.ISO8601Format(), sessionLabel: "ops/main")
        })
        let loaded = try await core.message(WatchMessageRequest(messageID: "msg-1"))
        let message = try XCTUnwrap(loaded)
        XCTAssertEqual(message.title, "Backup finished")
        XCTAssertEqual(message.origin, "claude · ops/main")
        XCTAssertEqual(message.sentAt, tapped)
        XCTAssertEqual(message.content?.count, WatchWire.contentLimit + 1, "Cut with an ellipsis")
        XCTAssertTrue(message.complete)
        XCTAssertEqual(try WatchWire.decode(WatchMessage.self, from: WatchWire.encode(message)), message)
    }

    func testWithoutAnAccountTheIPhoneHasNoMessage() async throws {
        let core = WatchBridgeCore(submit: { _, _ in nil }, fetch: { nil })
        let message = try await core.message(WatchMessageRequest(messageID: "msg-1"))
        XCTAssertNil(message)
    }

    private func notification(userInfo: [AnyHashable: Any], title: String = "", body: String = "")
        -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.userInfo = userInfo
        content.title = title
        content.body = body
        return content
    }
}
