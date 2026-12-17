// Deterministic history transport with explicit request barriers for sync tests.
// Exports HistoryTestAPI, HistoryRecorder, and historyRow fixtures to this test target.
// Depends on XCTest and HibossKit; no network or credential storage is used.

import Foundation
@testable import HibossKit

actor HistoryTestAPI: BossServing, SessionsServing {
    var pages: [HistoryResponse]
    var cursors: [String?] = []
    var blocked = false
    var gate: CheckedContinuation<Void, Never>?
    var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
    var eventContinuation: AsyncThrowingStream<BossEvent, Error>.Continuation?
    var queuedEvents: [BossEvent] = []
    var inventoryObserver: (@Sendable () -> Void)?

    init(_ pages: [HistoryResponse]) {
        self.pages = pages
    }

    func fetchHistory() async throws -> [HistoryMessage] { [] }
    func fetchMessage(_ messageID: MessageID) async throws -> MessageDetail { throw URLError(.badURL) }
    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome { .accepted }
    func messageStream() async -> AsyncThrowingStream<BossEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<BossEvent, Error>.makeStream()
        eventContinuation = continuation
        for event in queuedEvents { continuation.yield(event) }
        queuedEvents = []
        return stream
    }
    func sendEvent() {
        let event = BossEvent.message(OptionMessage(id: "event", body: "new note"))
        if let eventContinuation { eventContinuation.yield(event) } else { queuedEvents.append(event) }
    }
    func observeInventory(_ observer: @escaping @Sendable () -> Void) { inventoryObserver = observer }
    nonisolated var sessionInventoryKey: String { "history-test-\(ObjectIdentifier(self).hashValue)" }
    func sessionPage(after cursor: String?) async throws -> SessionInventoryPage {
        inventoryObserver?()
        return SessionInventoryPage(sessions: [])
    }
    func feedStream() async -> AsyncThrowingStream<HistoryMessage, Error> { AsyncThrowingStream { _ in } }

    func fetchHistoryPage(updatedAfter: String?) async throws -> HistoryResponse {
        cursors.append(updatedAfter)
        let page = pages.count > 1 ? pages.removeFirst() : pages[0]
        let ready = waiters.filter { $0.0 <= cursors.count }
        waiters.removeAll { $0.0 <= cursors.count }
        for (_, waiter) in ready { waiter.resume() }
        if blocked { await withCheckedContinuation { gate = $0 } }
        return page
    }

    func blockNext() { blocked = true }
    func release() {
        blocked = false
        gate?.resume()
        gate = nil
    }

    func waitForRequests(_ count: Int) async {
        if cursors.count >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }
}

@MainActor
final class HistoryRecorder {
    var publications: [[HistoryMessage]] = []
    var errors: [String] = []

    func receive(_ rows: [HistoryMessage]?, _ error: HistorySyncError?) {
        if let rows { publications.append(rows) }
        if let error { errors.append(error.localizedDescription) }
    }
}

func historyRow(_ id: String, day: Int = 1, body: String = "note") -> HistoryMessage {
    HistoryMessage(
        id: MessageID(rawValue: id), body: body, direction: "agent_to_boss",
        status: "delivered", priority: "normal", createdAt: "2026-10-0\(day)T00:00:00Z",
        updatedAt: "2026-10-10 10:00:00"
    )
}

final class HistoryTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date()
    var now: Date { lock.withLock { date } }
    func advance(seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
}
