// Watch bridge: one answer per Watch request, outcome mapping and the decision snapshot.

import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class WatchBridgeCoreTests: XCTestCase {
    private let request = WatchSubmit(requestID: "req-1", messageID: "msg-1", choice: "Ship")

    func testARepeatedRequestWhileSendingAnswersOnce() async {
        var calls = 0
        let gate = AsyncGate()
        let core = WatchBridgeCore(submit: { _, _ in
            calls += 1
            await gate.wait()
            return .accepted
        }, fetch: { [] })
        let request = request
        let first = Task { @MainActor in await core.handle(request) }
        let second = Task { @MainActor in await core.handle(request) }
        await Task.yield()
        gate.open()
        let outcomes = [await first.value, await second.value]
        XCTAssertEqual(outcomes, [.sent, .sent])
        XCTAssertEqual(calls, 1)
    }

    func testARepeatAfterSendingReturnsTheFirstOutcome() async {
        var calls = 0
        let core = WatchBridgeCore(submit: { _, _ in calls += 1; return .accepted }, fetch: { [] })
        _ = await core.handle(request)
        let again = await core.handle(request)
        XCTAssertEqual(again, .sent)
        XCTAssertEqual(calls, 1)
    }

    func testARetryAfterAFailureSendsAgain() async {
        var results: [DecisionSubmission] = [.failed("offline"), .accepted]
        let core = WatchBridgeCore(submit: { _, _ in results.removeFirst() }, fetch: { [] })
        let first = await core.handle(request)
        let retry = await core.handle(request)
        XCTAssertEqual(first, .failed("offline"))
        XCTAssertEqual(retry, .sent)
    }

    /// A lost reply followed by a lost bridge memory: the repeat meets a closed decision, and the
    /// Watch learns what was recorded instead of being told its answer was not sent.
    func testAClosedDecisionReportsWhoAnswered() async {
        let recorded = WatchClosure(answer: "Ship", device: "iPhone", automatic: false)
        var looked: [MessageID] = []
        let core = WatchBridgeCore(submit: { _, _ in .alreadyResolved }, fetch: { [] },
                                   lookup: { looked.append($0); return recorded })
        let outcome = await core.handle(request)
        XCTAssertEqual(outcome, .closed(recorded))
        XCTAssertEqual(looked, [MessageID(rawValue: "msg-1")])
    }

    func testClosureReadsTheLastBossReply() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let root = ask("ship", now: now, deadline: now)
        let device = AnsweringDevice(clientID: "c", kind: "macos", label: "Mac mini")
        let reply = HistoryMessage(
            id: "ship-reply", body: "Hold", direction: "boss_to_agent", status: "replied", priority: "normal",
            replyTo: "ship", metadata: MessageMetadata(options: [], answeredBy: device),
            createdAt: now.ISO8601Format())
        let automatic = HistoryMessage(
            id: "ship-auto", body: "Hold", direction: "boss_to_agent", status: "replied", priority: "normal",
            replyTo: "ship", metadata: MessageMetadata(options: [], isAutoDefault: true),
            createdAt: now.ISO8601Format())
        XCTAssertEqual(WatchBridgeCore.closure(MessageDetail(message: root, replies: [reply])),
                       WatchClosure(answer: "Hold", device: "Mac mini", automatic: false))
        XCTAssertEqual(WatchBridgeCore.closure(MessageDetail(message: root, replies: [automatic])).automatic, true)
        XCTAssertEqual(WatchBridgeCore.closure(MessageDetail(message: root, replies: [])),
                       WatchClosure(answer: nil, device: nil, automatic: false))
    }

    func testOutcomeMapping() {
        let device = AnsweringDevice(clientID: "c", kind: "ios", label: "iPhone")
        XCTAssertEqual(WatchBridgeCore.outcome(nil), .signedOut)
        XCTAssertEqual(WatchBridgeCore.outcome(.accepted), .sent)
        XCTAssertEqual(WatchBridgeCore.outcome(.acceptedOn(device)), .sent)
        XCTAssertEqual(WatchBridgeCore.outcome(.alreadyResolved), .closed(nil))
        XCTAssertEqual(WatchBridgeCore.outcome(.busy), .busy)
        XCTAssertEqual(WatchBridgeCore.outcome(.failed("x")), .failed("x"))
    }

    func testSnapshotCarriesWhatTheWatchShows() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(600)
        let long = String(repeating: "a", count: WatchWire.excerptLimit + 50)
        let snapshot = WatchBridgeCore.snapshot([ask("ship", now: now, deadline: deadline, content: long)],
                                                connected: true, now: now)
        let decision = try XCTUnwrap(snapshot.decisions.first)
        XCTAssertEqual(decision.id, "ship")
        XCTAssertEqual(decision.options, ["Ship", "Hold"])
        XCTAssertEqual(decision.defaultOption, "Hold")
        XCTAssertEqual(decision.deadline, deadline)
        XCTAssertTrue(decision.urgent)
        XCTAssertEqual(decision.kind, .choice)
        XCTAssertEqual(decision.origin, "Build Agent · hiboss/main")
        XCTAssertEqual(decision.excerpt?.count, WatchWire.excerptLimit + 1, "Cut with an ellipsis")
        XCTAssertEqual(snapshot.generatedAt, now)
    }

    func testSnapshotSurvivesTheWire() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = WatchBridgeCore.snapshot([ask("ship", now: now, deadline: now.addingTimeInterval(60))],
                                                connected: true, now: now)
        let decoded = try WatchWire.decode(WatchSnapshot.self, from: WatchWire.encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
        let outcome = WatchOutcome.failed("offline")
        XCTAssertEqual(try WatchWire.decode(WatchOutcome.self, from: WatchWire.encode(outcome)), outcome)
    }

    func testRefreshWithoutAnAccountIsEmptyAndDisconnected() async throws {
        let core = WatchBridgeCore(submit: { _, _ in nil }, fetch: { nil })
        let snapshot = try await core.refresh()
        XCTAssertFalse(snapshot.connected)
        XCTAssertTrue(snapshot.decisions.isEmpty)
    }

    func testDeadlineNeverPresentsADefaultAsAnAnswer() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func decision(deadline: Date?, defaultOption: String?) -> WatchDecision {
            WatchDecision(id: "d", title: "t", excerpt: nil, options: ["A", "B"], defaultOption: defaultOption,
                          deadline: deadline, urgent: false, origin: "o", kind: .choice)
        }
        let later = now.addingTimeInterval(60)
        XCTAssertEqual(WatchDeadline(decision(deadline: later, defaultOption: "B")), .defaultAt(later, option: "B"))
        XCTAssertEqual(WatchDeadline(decision(deadline: later, defaultOption: nil)), .expiresAt(later))
        XCTAssertEqual(WatchDeadline(decision(deadline: nil, defaultOption: "B")), .none,
                       "A default without a deadline is never taken")
        XCTAssertTrue(WatchDeadline.expiresAt(now).isPast(at: now))
        XCTAssertFalse(WatchDeadline.none.isPast(at: now))
    }

    func testAnswerStateAfterEachOutcome() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(WatchAnswer.settled("Hold", by: .sent, at: now), .sent("Hold", at: now))
        let closure = WatchClosure(answer: "Ship", device: "Mac mini", automatic: false)
        XCTAssertEqual(WatchAnswer.settled("Hold", by: .closed(closure), at: now), .closed("Hold", closure))
        XCTAssertEqual(WatchAnswer.settled("Hold", by: .busy, at: now), .failed("Hold", reason: .busy))
        XCTAssertEqual(WatchAnswer.settled("Hold", by: .signedOut, at: now), .failed("Hold", reason: .signedOut))
        XCTAssertEqual(WatchAnswer.settled("Hold", by: .failed("x"), at: now), .failed("Hold", reason: .other("x")))
    }

    private func ask(_ id: String, now: Date, deadline: Date, content: String? = nil) -> HistoryMessage {
        HistoryMessage(
            id: MessageID(rawValue: id), body: "Ship the release?", agentName: "Build Agent",
            direction: "agent_to_boss", status: "delivered", priority: "high", mode: "blocking",
            metadata: MessageMetadata(options: ["Ship", "Hold"], defaultOption: "Hold", content: content),
            expiresAt: deadline.ISO8601Format(), createdAt: now.addingTimeInterval(-60).ISO8601Format(),
            sessionId: "session-\(id)", sessionLabel: "hiboss/main")
    }
}

/// Holds a fake submission until the test opens it.
@MainActor
private final class AsyncGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
