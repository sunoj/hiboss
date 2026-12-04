// Handled state of bot-channel alerts: the API contract (paths, bodies, decoding), the store's optimistic
// marks with their server answer, the revert on failure, "mark all" and undo below the watermark, the
// reload when a new alert arrives, folded rows and the Alerts count. No live server.
// Dependencies: XCTest, HibossKit, BotFixtures, HTTPTestProtocol.

import XCTest
@testable import HibossKit

@MainActor
final class ChannelAlertsTests: XCTestCase {
    private typealias Fx = BotFixtures
    private let session = "bot-session"

    private func alert(_ id: String, minutesAgo: Double, title: String = "Disk usage high") -> HistoryMessage {
        let time = ISODate.string(from: Date().addingTimeInterval(-minutesAgo * 60))
        return Fx.message(id, at: time, cards: [Fx.card(title: title, color: Fx.amber)],
                          channel: BotChannelClass(kind: .alert, severity: .warning))
    }

    private func setUp(_ messages: [HistoryMessage]) async -> (ChannelAlertsStore, LocalChannelAlertsService, [BotEvent]) {
        let service = LocalChannelAlertsService(messages: messages, channels: [session])
        let store = ChannelAlertsStore(api: service)
        await store.load()
        return (store, service, Fx.events(messages))
    }

    func testEntryDecodesTheServerShapeAndReadsTheWatermark() throws {
        let text = #"{"session_id":"s","handled_through":"2026-11-30T14:00:00.000Z","handled":["m9"],"unhandled":2,"latest_unhandled":{"id":"m8","title":"Signer offline","severity":"critical","created_at":"2026-11-30T15:00:00.000Z"}}"#
        let entry = try JSONDecoder().decode(ChannelAlertEntry.self, from: Data(text.utf8))
        XCTAssertEqual(entry.latestUnhandled?.severity, .critical)
        XCTAssertTrue(entry.isHandled("m9", time: .now), "a marked id")
        XCTAssertTrue(entry.isHandled("m1", time: try XCTUnwrap(ISODate.parse("2026-11-30T14:00:00Z"))))
        XCTAssertFalse(entry.isHandled("m2", time: try XCTUnwrap(ISODate.parse("2026-11-30T14:00:01Z"))))
        let none = try JSONDecoder().decode(ChannelAlertEntry.self, from: Data(
            #"{"session_id":"s","handled_through":null,"handled":[],"unhandled":0,"latest_unhandled":null}"#.utf8))
        XCTAssertNil(none.latestUnhandled)
    }

    /// Alerts below the loaded page keep the count up; the banner offers them, and an old one is
    /// never the sidebar caption.
    func testEarlierUnhandledCountsAlertsOutsideTheLoadedPageAndOldOnesLeaveTheCaption() async throws {
        let messages = [alert("old1", minutesAgo: 3 * 1440), alert("old2", minutesAgo: 2 * 1440),
                        alert("new1", minutesAgo: 20, title: "Signer offline")]
        let (store, _, events) = await setUp(messages)
        let loaded = events.filter { $0.id == "new1" }
        XCTAssertEqual(store.earlierUnhandled(sessionID: session, loaded: loaded), 2)
        XCTAssertEqual(store.earlierUnhandled(sessionID: session, loaded: events), 0, "everything is loaded")
        await store.mark(loaded, sessionID: session)
        XCTAssertNil(store.latestUnhandled(sessionID: session), "a two-day-old alert is not the caption")
        XCTAssertEqual(store.earlierUnhandled(sessionID: session, loaded: loaded), 2)
        await store.markAll(sessionID: session)
        XCTAssertEqual(store.earlierUnhandled(sessionID: session, loaded: loaded), 0)
    }

    func testAPICallsTheHandledEndpoints() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AlertsURLProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        defer { urlSession.invalidateAndCancel() }
        let api = HibossAPI(config: ConnectionConfig(serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")),
                                                     bossToken: "test-token"), session: urlSession)
        AlertsURLProtocol.requests = []
        let channels = try await api.channelAlerts()
        _ = try await api.markChannelAlertHandled("m1", sessionID: "bot session")
        _ = try await api.markAllChannelAlertsHandled(sessionID: "bot session")
        _ = try await api.unmarkChannelAlertHandled("m1", sessionID: "bot session")
        XCTAssertEqual(channels.map(\.sessionID), ["s"])
        XCTAssertEqual(AlertsURLProtocol.requests.map(\.method), ["GET", "POST", "POST", "DELETE"])
        XCTAssertEqual(AlertsURLProtocol.requests.map(\.path), ["/api/boss/channel-alerts",
            "/api/sessions/bot session/alerts/handled", "/api/sessions/bot session/alerts/handled",
            "/api/sessions/bot session/alerts/handled/m1"])
        XCTAssertEqual(AlertsURLProtocol.requests.map(\.body), [nil, #"{"message_id":"m1"}"#, #"{"all":true}"#, nil])
    }

    func testMarkShowsAtOnceThenTakesTheServerAnswerAndUndoRestores() async throws {
        let messages = [alert("a1", minutesAgo: 30), alert("a2", minutesAgo: 10, title: "Signer offline")]
        let (store, _, events) = await setUp(messages)
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.id, "a2")
        let newest = try XCTUnwrap(events.first { $0.id == "a2" })
        let task = Task { await store.mark([newest], sessionID: session) }
        await Task.yield()
        XCTAssertTrue(store.isHandled(newest, sessionID: session), "optimistic")
        await task.value
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.id, "a1", "the server names the next one")
        XCTAssertEqual(store.entry(sessionID: session)?.unhandled, 1)
        await store.unmark([newest], sessionID: session)
        XCTAssertFalse(store.isHandled(newest, sessionID: session))
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.id, "a2")
        XCTAssertNil(store.writeError)
    }

    func testAReloadThatStartedBeforeAMarkDoesNotUndoIt() async throws {
        let messages = [alert("a1", minutesAgo: 5)]
        let inner = LocalChannelAlertsService(messages: messages, channels: [session])
        let gated = GatedLoadService(inner: inner)
        let store = ChannelAlertsStore(api: gated)
        await store.load()
        await gated.hold()
        let reload = Task { await store.load() }
        while await !gated.isWaiting { await Task.yield() }
        await store.mark(Fx.events(messages), sessionID: session)
        await gated.release()
        await reload.value
        XCTAssertTrue(store.isHandled(Fx.events(messages)[0], sessionID: session), "the stale answer is dropped")
        await store.load()
        XCTAssertTrue(store.isHandled(Fx.events(messages)[0], sessionID: session), "a later reload agrees")
    }

    func testAFailedMarkRevertsAndExplains() async throws {
        let (store, service, events) = await setUp([alert("a1", minutesAgo: 5)])
        await service.failWrites(with: HibossAPIError.requestFailed(status: 500, message: ""))
        await store.mark(events, sessionID: session)
        XCTAssertFalse(store.isHandled(events[0], sessionID: session))
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.id, "a1")
        XCTAssertNotNil(store.writeError)
    }

    func testMarkAllThenUndoOneBelowTheWatermarkKeepsTheOthersHandled() async throws {
        let messages = [alert("a1", minutesAgo: 30), alert("a2", minutesAgo: 20), alert("a3", minutesAgo: 10)]
        let (store, _, events) = await setUp(messages)
        await store.markAll(sessionID: session)
        XCTAssertTrue(events.allSatisfy { store.isHandled($0, sessionID: session) })
        XCTAssertFalse(store.hasUnhandled(sessionID: session, events: events))
        let middle = try XCTUnwrap(events.first { $0.id == "a2" })
        await store.unmark([middle], sessionID: session)
        XCTAssertEqual(events.filter { !store.isHandled($0, sessionID: session) }.map(\.id), ["a2"])
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.id, "a2")
    }

    func testAFoldedRowMarksEveryMemberAndCountsLeaveAll() async throws {
        let messages = [Fx.diskWarning("w1", at: ISODate.string(from: Date().addingTimeInterval(-1_200)), host: "db-1"),
                        Fx.diskWarning("w2", at: ISODate.string(from: Date().addingTimeInterval(-600)), host: "db-1")]
        let (store, _, events) = await setUp(messages)
        let rows = BotEventGrouping.items(events)
        guard case let .event(group) = try XCTUnwrap(rows.first), group.count == 2 else { return XCTFail("one ×2 row") }
        let handling = try XCTUnwrap(store.handling(for: group, sessionID: session))
        XCTAssertFalse(handling.isHandled)
        await store.mark(group.events, sessionID: session)
        XCTAssertEqual(store.handling(for: group, sessionID: session)?.isHandled, true)
        let counts = BotEventGrouping.counts(events) { store.isHandled($0, sessionID: self.session) }
        XCTAssertEqual(counts, BotFilterCounts(alerts: 0, handledAlerts: 2))
        XCTAssertEqual(counts[.all], 2)
        XCTAssertEqual(counts[.alerts], 0)
    }

    func testAnUnstampedCardIsNotMarkableAndOffersNoButton() throws {
        let store = ChannelAlertsStore(api: LocalChannelAlertsService(alerts: [:]))
        let old = Fx.events([Fx.message("w0", at: "2026-11-01T10:00:00Z",
                                        cards: [Fx.card(title: "Disk usage high", color: Fx.amber)])])
        XCTAssertEqual(old[0].kind, .alert)
        XCTAssertFalse(old[0].isMarkable)
        XCTAssertNil(store.handling(for: BotFoldGroup(id: "w0", events: old), sessionID: session))
    }

    func testANewAlertMessageReloads() async throws {
        let (store, service, _) = await setUp([alert("a1", minutesAgo: 30)])
        store.noteMessages([alert("a1", minutesAgo: 30)])
        await service.add(.init(id: "a9", title: "Queue stalled", severity: .critical, time: .now), sessionID: session)
        store.noteMessages([alert("a1", minutesAgo: 30), alert("a9", minutesAgo: 0, title: "Queue stalled")])
        let deadline = Date().addingTimeInterval(5)
        while store.latestUnhandled(sessionID: session)?.id != "a9", Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(store.latestUnhandled(sessionID: session)?.severity, .critical)
    }
}

/// Answers a held reload with the state from before it was held, after `release()`.
private actor GatedLoadService: ChannelAlertsServing {
    let inner: LocalChannelAlertsService
    private var held = false
    private var waiter: CheckedContinuation<Void, Never>?
    init(inner: LocalChannelAlertsService) { self.inner = inner }

    var isWaiting: Bool { waiter != nil }
    func hold() { held = true }
    func release() { held = false; waiter?.resume(); waiter = nil }

    func channelAlerts() async throws -> [ChannelAlertEntry] {
        let snapshot = try await inner.channelAlerts()
        if held { await withCheckedContinuation { waiter = $0 } }
        return snapshot
    }
    func markChannelAlertHandled(_ id: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await inner.markChannelAlertHandled(id, sessionID: sessionID)
    }
    func markAllChannelAlertsHandled(sessionID: String) async throws -> ChannelAlertEntry {
        try await inner.markAllChannelAlertsHandled(sessionID: sessionID)
    }
    func unmarkChannelAlertHandled(_ id: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await inner.unmarkChannelAlertHandled(id, sessionID: sessionID)
    }
}

private final class AlertsURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    struct Seen: Sendable { let method: String; let path: String; let body: String? }
    nonisolated(unsafe) static var requests: [Seen] = []
    static let entry = #"{"session_id":"s","handled_through":null,"handled":[],"unhandled":0,"latest_unhandled":null}"#

    override func startLoading() {
        let body = request.httpBodyStream.map { stream -> String in
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return String(decoding: data, as: UTF8.self)
        } ?? request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        let path = request.url?.path(percentEncoded: false) ?? ""
        Self.requests.append(Seen(method: request.httpMethod ?? "", path: path, body: body))
        let text = path.hasSuffix("channel-alerts") ? #"{"channels":[\#(Self.entry)]}"# : Self.entry
        complete {
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(text.utf8))
        }
    }
}
