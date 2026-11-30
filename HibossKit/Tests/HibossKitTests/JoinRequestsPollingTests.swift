// Polling cadence for join requests: one read per connection, more only while a surface watches.
// Exports: JoinRequestsPollingTests.
// Dependencies: XCTest, HibossKit's JoinRequestsModel, and StubJoinService.

import Foundation
import XCTest
@testable import HibossKit

@MainActor
final class JoinRequestsPollingTests: XCTestCase {
    func testPollReadsOnceWhileNothingWatchesAndActivationReadsAgain() async throws {
        let service = StubJoinService(lists: [[JoinRequestsModelTests.mini]])
        let model = JoinRequestsModel(pollInterval: .milliseconds(2)) { service }

        let polling = Task { await model.poll() }
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(service.listCalls, 1, "no surface is visible, so the poller must stay quiet")

        await model.refresh() // what the app runs when it becomes active
        XCTAssertEqual(service.listCalls, 2)
        polling.cancel()
        await polling.value
    }

    /// With nothing on screen a new request must still reach the menu bar, only far less often.
    func testPollStillReadsOnTheBackgroundIntervalWhileNothingWatches() async throws {
        let service = StubJoinService(lists: [[JoinRequestsModelTests.mini]])
        let model = JoinRequestsModel(pollInterval: .milliseconds(2), backgroundInterval: .milliseconds(40)) { service }

        let polling = Task { await model.poll() }
        try await Task.sleep(for: .milliseconds(200))
        polling.cancel()
        await polling.value
        XCTAssertGreaterThanOrEqual(service.listCalls, 2, "the background interval keeps announcing new requests")
        XCTAssertLessThan(service.listCalls, 15, "far fewer reads than the 2 ms visible cadence would make")
    }

    func testWatchingSurfaceResumesPeriodicReads() async throws {
        let service = StubJoinService(lists: [[JoinRequestsModelTests.mini]])
        let model = JoinRequestsModel(pollInterval: .milliseconds(2)) { service }
        let polling = Task { await model.poll() }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(service.listCalls, 1)

        let watching = Task { await model.watch() }
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertGreaterThan(service.listCalls, 2, "a visible surface polls every interval")

        watching.cancel()
        await watching.value
        try await Task.sleep(for: .milliseconds(10))
        let settled = service.listCalls
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(service.listCalls, settled, "polling stops once the surface goes away")
        polling.cancel()
        await polling.value
    }

    func testDecisionWhileWatchedReloadsTheList() async throws {
        let service = StubJoinService(lists: [[JoinRequestsModelTests.mini], [JoinRequestsModelTests.lab]])
        let model = JoinRequestsModel(pollInterval: .seconds(60)) { service }
        let watching = Task { await model.watch() }
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertEqual(service.listCalls, 1)

        _ = await model.approve(JoinRequestsModelTests.mini)

        XCTAssertEqual(service.listCalls, 2)
        XCTAssertEqual(model.requests.map(\.id), ["jr-2"])
        watching.cancel()
        await watching.value
    }
}
