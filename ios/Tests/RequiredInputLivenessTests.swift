// Regression coverage for a connected inbox with an unhealthy required-input stream.
// Exports RequiredInputLivenessTests; verifies errors without authorizing all-clear.
// Dependencies: InboxStore, ControlledInputAPI, Combine and XCTest.

import Combine
import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class RequiredInputLivenessTests: XCTestCase {
    func testSilentRequiredStreamEscalatesWhileMainStreamIsConnected() async {
        let api = ControlledInputAPI()
        let store = InboxStore(decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        await api.waitForStream(0)
        await wait(8.2)
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertFalse(store.hasCompleteRequiredInputs)
        XCTAssertNotNil(store.requiredInputError, "Missing ready must become an actionable source failure")
    }

    func testCleanRequiredStreamEndReconnectsWithoutAnImmediateError() async {
        let api = ControlledInputAPI()
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        await api.sendReady(to: 0)
        await loaded(store)
        await api.disconnect(0)
        await api.waitForStream(1)
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertFalse(store.hasCompleteRequiredInputs)
        XCTAssertNil(store.requiredInputError, "a routine stream rotation is not a failure")
        XCTAssertTrue(store.requiredInputLoaded, "routine rotation retains the authoritative list")
    }

    func testRoutineMessageStreamRotationStaysConnected() async {
        let api = ControlledInputAPI()
        await api.endMessageStreamsCleanly()
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        var states: [ConnectionState] = []
        for _ in 0..<25 {
            await wait(0.02)
            states.append(store.connectionState)
        }
        XCTAssertTrue(states.allSatisfy { $0 == .connected },
                      "a clean server rotation must not show a reconnect state: \(states)")
    }

    func testFailedMessageStreamStaysFailedUntilAReconnectHolds() async {
        let api = ControlledInputAPI()
        await api.failMessageStreams(true)
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        var states: [ConnectionState] = []
        let observation = store.$connectionState.sink { states.append($0) }
        store.start(api: api)
        defer { store.stop() }
        await wait(0.5)
        let afterFailure = states.drop { if case .failed = $0 { false } else { true } }
        XCTAssertFalse(afterFailure.isEmpty, "the stream failure must be shown: \(states)")
        XCTAssertTrue(afterFailure.allSatisfy { if case .failed = $0 { true } else { false } },
                      "a reconnect attempt must not flash connecting or connected: \(states)")
        await api.failMessageStreams(false)
        await wait(0.8)
        XCTAssertEqual(store.connectionState, .connected, "a quiet stream that holds is connected")
        withExtendedLifetime(observation) {}
    }

    func testActivationDoesNotFlashConnectedWhenMessageStreamStillFails() async {
        let api = ControlledInputAPI()
        await api.failMessageStreams(true)
        let store = InboxStore(reconnectDelay: .seconds(30), decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        let failure = ConnectionState.failed(URLError(.cannotConnectToHost).localizedDescription)
        await waitUntil { store.connectionState == failure }
        XCTAssertEqual(store.connectionState, failure)

        let retried = expectation(description: "foreground retry also fails")
        var states: [ConnectionState] = []
        let observation = store.$connectionState.dropFirst().sink {
            states.append($0)
            if $0 == failure { retried.fulfill() }
        }
        store.refreshOnActivation()
        await fulfillment(of: [retried], timeout: 3)
        XCTAssertEqual(states, [failure], "an activation retry must not report connected while still offline")
        withExtendedLifetime(observation) {}
    }

    func testForegroundRetriesLateMessageStreamFailuresWithoutGrowingDelay() async throws {
        let delays = try await quietReconnectDelays(afterActivation: true, reconnectDelay: .milliseconds(250))
        XCTAssertLessThan(try XCTUnwrap(delays.first), .milliseconds(600), "Recovery delays: \(delays)")
        XCTAssertLessThan(try XCTUnwrap(delays.max()), .milliseconds(600), "Recovery delays: \(delays)")
    }

    func testAcceptedQuietMessageStreamResetsBackoffEvenWithoutActivation() async throws {
        let delays = try await quietReconnectDelays(afterActivation: false, reconnectDelay: .milliseconds(50))
        let spread = try XCTUnwrap(delays.max()) - XCTUnwrap(delays.min())
        XCTAssertLessThan(spread, .milliseconds(250), "Recovery delays: \(delays)")
    }

    private func quietReconnectDelays(afterActivation: Bool, reconnectDelay: Duration) async throws -> [Duration] {
        let api = ControlledInputAPI()
        let store = InboxStore(reconnectDelay: reconnectDelay, decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        await api.sendReady(to: 0)
        await store.historyTask?.value
        await waitUntil { store.hasCompleteRequiredInputs && store.connectionState == .connected }
        try await Task.sleep(for: reconnectDelay)

        var delays: [Duration] = []
        for cycle in 1...5 {
            XCTAssertEqual(store.connectionState, .connected, "before cycle \(cycle)")
            if afterActivation { store.refreshOnActivation() } else { store.refreshHistory() }
            await store.historyTask?.value
            let reads = await api.historyReads
            XCTAssertEqual(reads, cycle + 1)
            XCTAssertNil(store.loadError)
            XCTAssertTrue(store.hasCompleteRequiredInputs)
            delays.append(try await measureQuietRecovery(store, api: api))
        }
        return delays
    }

    private func measureQuietRecovery(_ store: InboxStore, api: ControlledInputAPI) async throws -> Duration {
        let reconnected = expectation(description: "quiet stream accepted after dropping")
        var failedAt: ContinuousClock.Instant?
        var delay: Duration?
        let observation = store.$connectionState.sink { state in
            if case .failed = state { failedAt = .now }
            if state == .connected, let failedAt, delay == nil {
                delay = failedAt.duration(to: .now)
                reconnected.fulfill()
            }
        }
        await api.dropMessageStream()
        await fulfillment(of: [reconnected], timeout: 12)
        withExtendedLifetime(observation) {}
        return try XCTUnwrap(delay)
    }

    private func loaded(_ store: InboxStore) async {
        let loaded = expectation(description: "required-input snapshot")
        let observation = store.$requiredInputLoaded.filter { $0 }.prefix(1).sink { _ in loaded.fulfill() }
        await fulfillment(of: [loaded], timeout: 3)
        withExtendedLifetime(observation) {}
    }

    private func wait(_ seconds: TimeInterval) async {
        let elapsed = expectation(description: "coverage deadline")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { elapsed.fulfill() }
        await fulfillment(of: [elapsed], timeout: seconds + 2)
    }
}
