// Unit coverage for notification filtering, deduplication, formatting, and authorization.
// Exports: MessageNotificationTests using a fake center without OS notification access.
// Dependencies: XCTest, HibossKit, and the macOS notification store.

import Combine
import XCTest
import HibossKit
@testable import HibossIsland

@MainActor
final class MessageNotificationTests: XCTestCase {
    private var defaults: UserDefaults = .standard
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "MessageNotificationTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDecisionsNotifyLoudlyAndExpiredDecisionsDoNot() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message(metadata: MessageMetadata(options: ["Yes", "No"])))
        await store.receive(message(id: "expired", metadata: MessageMetadata(options: ["Yes"], isExpired: true)))
        await store.receive(message(id: "critical", priority: "critical", metadata: MessageMetadata(options: ["Yes"])))
        XCTAssertEqual(center.notices.map(\.messageID), ["plain", "critical"])
        XCTAssertEqual(center.notices.map(\.sound), [true, true])
        XCTAssertEqual(center.notices.map(\.level), [.active, .timeSensitive])
        XCTAssertEqual(center.notices.first?.body, "ping\nYes · No")
    }

    func testADecisionFirstSeenAfterItClosedDoesNotNotify() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        for status in ["replied", "resolved", "expired"] {
            await store.receive(message(id: MessageID(rawValue: status),
                metadata: MessageMetadata(options: ["Yes"]), status: status))
        }
        XCTAssertTrue(center.notices.isEmpty)
    }

    func testASnapshotThatListedTheDecisionBeforeThePostStillWithdrawsIt() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        store.settle(openDecisions: ["ask"])
        await store.receive(message(id: "ask", metadata: MessageMetadata(options: ["Yes"])))
        store.settle(openDecisions: [])
        XCTAssertEqual(center.removed, ["ask"])
    }

    func testSettledDecisionsAreWithdrawnOnlyAfterASnapshotListedThem() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message(id: "ask", metadata: MessageMetadata(options: ["Yes"])))
        await store.receive(message(id: "note"))
        store.settle(openDecisions: [])
        XCTAssertTrue(center.removed.isEmpty, "a snapshot older than the arrival must not withdraw it")
        store.settle(openDecisions: ["ask"])
        XCTAssertTrue(center.removed.isEmpty)
        store.settle(openDecisions: [])
        XCTAssertEqual(center.removed, ["ask"])
        store.settle(openDecisions: [])
        XCTAssertEqual(center.removed, ["ask"])
    }

    func testEveryFirstAgentMessageIsAnArrivalEvenWithoutANotice() async {
        let store = MessageNotificationStore(center: RecordingNotificationCenter(), defaults: defaults)
        var arrived: [MessageID] = []
        let subscription = store.arrivals.sink { arrived.append($0.id) }
        store.setEnabled(false)
        await store.receive(message(metadata: MessageMetadata(options: ["Yes"])))
        await store.receive(message(metadata: MessageMetadata(options: ["Yes"])))
        XCTAssertEqual(arrived.count, 1)
        subscription.cancel()
    }

    func testIncomingAndOutgoingHistoryRefreshEvenWithNotificationsDisabled() async {
        let store = MessageNotificationStore(center: RecordingNotificationCenter(), defaults: defaults)
        store.setEnabled(false)
        var changed: [MessageID] = []
        store.onHistoryChange = { changed.append($0.id) }
        await store.receive(message(id: "inbound"))
        await store.receive(message(id: "outbound", direction: "boss_to_agent"))
        XCTAssertEqual(changed, ["inbound", "outbound"])
    }

    func testDuplicatesAreSkippedAcrossDisconnects() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message())
        store.disconnect()
        await store.receive(message())
        XCTAssertEqual(center.notices.count, 1)
    }

    func testBlockingAskWithoutOptionsNotifiesAsADecision() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        let ask = HistoryMessage(id: "blocking", body: "Review?", direction: "agent_to_boss",
            status: "delivered", priority: "normal", mode: "blocking", createdAt: "2026-09-11 12:00:00")
        await store.receive(ask)
        XCTAssertEqual(center.notices.map(\.messageID), ["blocking"])
        XCTAssertEqual(center.notices.first?.sound, true)
    }

    func testOnlyAgentToBossDirectionPosts() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message(id: "outbound", direction: "boss_to_agent"))
        await store.receive(message(id: "peer", direction: "agent_to_agent"))
        await store.receive(message())
        XCTAssertEqual(center.notices.map(\.messageID), ["plain"])
    }

    func testLowPriorityIsNotPostedByDefault() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message(id: "low", priority: "low"))
        await store.receive(message())
        XCTAssertEqual(center.notices.map(\.messageID), ["plain"])
    }

    func testServerTiersOverridesAndQuietHoursDecideTheNotice() async {
        var prefs = BossPreferences(push: [.high: PushRule(deliver: false, sound: true, level: .active)])
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults,
            preferences: { prefs }, now: { Date(timeIntervalSince1970: 1_792_584_000) })
        await store.receive(message(id: "normal"))
        await store.receive(message(id: "high", priority: "high"))
        await store.receive(message(id: "critical", priority: "critical"))
        XCTAssertEqual(center.notices.map(\.messageID), ["normal", "critical"])
        XCTAssertEqual(center.notices.map(\.sound), [false, true])
        XCTAssertEqual(center.notices.map(\.level), [.passive, .timeSensitive])
        prefs.quietHours = QuietHours(enabled: true, start: "11:00", end: "13:00", timezone: "UTC",
            days: [], criticalBypass: false)
        await store.receive(message(id: "quiet"))
        await store.receive(message(id: "urgent", priority: "critical"))
        XCTAssertEqual(center.notices.map(\.messageID).suffix(1), ["urgent"])
    }

    func testDecisionAlertsOffTierADecisionLikeAMessage() async {
        let prefs = BossPreferences(decisionAlerts: false)
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults, preferences: { prefs })
        await store.receive(message(id: "quiet", metadata: MessageMetadata(options: ["Yes"])))
        await store.receive(message(id: "tiered", priority: "high", metadata: MessageMetadata(options: ["Yes"])))
        XCTAssertEqual(center.notices.map(\.messageID), ["quiet", "tiered"])
        XCTAssertEqual(center.notices.map(\.sound), [false, true])
        XCTAssertEqual(center.notices.map(\.level), [.passive, .active])
    }

    func testTitleBodyAndThreadFormatting() {
        let notice = MessageNotice(message: message(body: "  first\n second\tthird  "))
        XCTAssertEqual(notice.title, "Builder · Release")
        XCTAssertEqual(notice.body, "first second third")
        XCTAssertEqual(notice.threadIdentifier, "session-1")
        XCTAssertEqual(notice.messageID, "plain")
    }

    func testBodyTruncationPreservesUnicodeCharacters() {
        let notice = MessageNotice(message: message(body: String(repeating: "👨‍👩‍👧‍👦", count: 300)))
        XCTAssertEqual(notice.body.count, MessageNotice.bodyLimit)
        XCTAssertEqual(notice.body.last, "…")
        XCTAssertEqual(notice.body.first, "👨‍👩‍👧‍👦")
    }

    func testMissingSessionUsesAgentOnlyAndNoThread() {
        let notice = MessageNotice(message: message(sessionID: nil, sessionLabel: "  "))
        XCTAssertEqual(notice.title, "Builder")
        XCTAssertEqual(notice.threadIdentifier, "")
    }

    func testToggleOffSuppressesPostingAndDoesNotReplayOnEnable() async {
        let center = RecordingNotificationCenter()
        let store = MessageNotificationStore(center: center, defaults: defaults)
        XCTAssertTrue(store.isEnabled)
        store.setEnabled(false)
        await store.receive(message())
        store.setEnabled(true)
        await store.receive(message())
        XCTAssertTrue(center.notices.isEmpty)
        await store.receive(message(id: "new"))
        XCTAssertEqual(center.notices.count, 1)
    }

    func testDisabledPreferencePersistsWithoutRequestingAuthorization() async {
        let center = RecordingNotificationCenter()
        center.status = .notDetermined
        let store = MessageNotificationStore(center: center, defaults: defaults)
        store.setEnabled(false)
        let restored = MessageNotificationStore(center: center, defaults: defaults)
        await restored.prepareAuthorization()
        XCTAssertFalse(restored.isEnabled)
        XCTAssertEqual(center.requestCount, 0)
    }

    func testFirstEnableRequestsAuthorizationOnlyOnce() async {
        let center = RecordingNotificationCenter()
        center.status = .notDetermined
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.prepareAuthorization()
        await store.prepareAuthorization()
        XCTAssertEqual(center.requestCount, 1)
        XCTAssertEqual(store.authorization, .authorized)
    }

    func testDeniedAuthorizationSuppressesPostingAndDoesNotPromptAgain() async {
        let center = RecordingNotificationCenter()
        center.status = .denied
        let store = MessageNotificationStore(center: center, defaults: defaults)
        await store.receive(message())
        XCTAssertEqual(store.authorization, .denied)
        XCTAssertEqual(center.requestCount, 0)
        XCTAssertTrue(center.notices.isEmpty)
    }

    func testFeedReconnectsAfterFailureAndEOFWithoutDuplicating() async throws {
        let center = RecordingNotificationCenter()
        let api = ReconnectingFeedAPI(message: message())
        let store = MessageNotificationStore(center: center, defaults: defaults,
            reconnectDelay: .milliseconds(20))
        store.connect(api: api)
        defer { store.disconnect() }
        for _ in 0..<100 {
            if await api.attempts >= 3 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let attempts = await api.attempts
        XCTAssertGreaterThanOrEqual(attempts, 3)
        XCTAssertEqual(center.notices.count, 1)
        store.disconnect()
        try await Task.sleep(for: .milliseconds(60))
        let stoppedAttempts = await api.attempts
        XCTAssertEqual(stoppedAttempts, attempts)
        XCTAssertEqual(store.connectionState, .disconnected)
    }

    private func message(
        id: MessageID = "plain", body: String = "ping", direction: String = "agent_to_boss",
        priority: String = "normal", metadata: MessageMetadata? = nil, sessionID: String? = "session-1",
        sessionLabel: String? = " Release ", status: String = "pending"
    ) -> HistoryMessage {
        HistoryMessage(id: id, body: body, agentName: " Builder ", direction: direction,
            status: status, priority: priority, metadata: metadata, createdAt: "2026-09-11 12:00:00",
            sessionId: sessionID, sessionLabel: sessionLabel)
    }
}

@MainActor
private final class RecordingNotificationCenter: MessageNotificationCenter {
    var isEnabled = true
    var status: MessageNotificationAuthorization = .authorized
    var notices: [MessageNotice] = []
    var requestCount = 0

    func authorization() async -> MessageNotificationAuthorization { status }
    func requestAuthorization() async throws { requestCount += 1; status = .authorized }
    var removed: [MessageID] = []
    func post(_ notice: MessageNotice) async throws { notices.append(notice) }
    func remove(_ messageIDs: [MessageID]) { removed += messageIDs }
}

private actor ReconnectingFeedAPI: BossServing {
    let message: HistoryMessage
    private(set) var attempts = 0

    init(message: HistoryMessage) { self.message = message }

    func feedStream() async -> AsyncThrowingStream<HistoryMessage, Error> {
        attempts += 1
        let shouldFail = attempts == 1
        return AsyncThrowingStream { continuation in
            if shouldFail {
                continuation.finish(throwing: TestError.rejected)
            } else {
                continuation.yield(message)
                continuation.finish()
            }
        }
    }

    func messageStream() async -> AsyncThrowingStream<BossEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func fetchHistory() async throws -> [HistoryMessage] { [] }
    func fetchMessage(_ messageID: MessageID) async throws -> MessageDetail { throw TestError.rejected }
    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome { .accepted }
}
