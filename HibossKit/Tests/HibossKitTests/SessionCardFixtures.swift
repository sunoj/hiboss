// Synthetic data for the session-card tests: the five catalog examples read from
// panel-runtime/fixtures/examples, and builders for checklist and test states of any size.
// Exports: SessionCardFixtures. Dependencies: Foundation and HibossKit.

import Foundation
import SwiftUI
@testable import HibossKit

enum SessionCardFixtures {
    static let catalogNames = ["todo.json", "e2e-test-run.json", "download-progress.json",
                               "benchmark-sweep.json", "service-monitor.json"]

    /// A catalog example from the repository (the source the kit's demo copies are made from).
    static func catalog(_ name: String) throws -> PanelFixture {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("panel-runtime/fixtures/examples").appendingPathComponent(name)
        return try PanelFixture(name: name, data: Data(contentsOf: url))
    }

    static func item(_ title: String, _ status: String, note: String? = nil) -> PanelValue {
        var object: [String: PanelValue] = ["title": .string(title), "status": .string(status)]
        if let note { object["note"] = .string(note) }
        return .object(object)
    }

    /// A checklist with the given counts, statuses interleaved so slot order is not item order.
    static func checklist(done: Int, inProgress: Int, blocked: Int, pending: Int) -> PanelValue {
        var queues: [[PanelValue]] = [
            (0..<pending).map { item("Pending step \($0)", "Pending") },
            (0..<blocked).map { item("Blocked step \($0)", "Blocked", note: "Waiting on 0x5EED review \($0)") },
            (0..<inProgress).map { item("Working step \($0)", "In progress") },
            (0..<done).map { item("Done step \($0)", "Done") },
        ]
        var items: [PanelValue] = []
        while queues.contains(where: { !$0.isEmpty }) {
            for index in queues.indices where !queues[index].isEmpty { items.append(queues[index].removeFirst()) }
        }
        let total = done + inProgress + blocked + pending
        let fraction = total == 0 ? PanelValue.null : .number(Double(done) / Double(total))
        return .object(["task": .object(["fraction": fraction, "items": .array(items)])])
    }

    static func tests(passed: Int, failed: Int, running: Int, pending: Int) -> PanelValue {
        let rows: [PanelValue] = (0..<passed).map { test("Passing journey \($0)", "passed", "12s") }
            + (0..<failed).map { test("Failing journey \($0) with a very long name that truncates", "failed", "19s") }
            + (0..<running).map { test("Running journey \($0)", "running", "—") }
            + (0..<pending).map { test("Queued journey \($0)", "pending", "—") }
        let total = passed + failed + running + pending
        return .object(["task": .object([
            "stage": .string("Running synthetic journeys"), "passed": .number(Double(passed)),
            "failed": .number(Double(failed)), "running": .number(Double(running)),
            "total": .number(Double(max(1, total))), "tests": .array(rows)])])
    }

    private static func test(_ name: String, _ status: String, _ duration: String) -> PanelValue {
        .object(["test": .string(name), "status": .string(status), "duration": .string(duration)])
    }

    /// Empty, partial and overflowing states for one catalog example.
    static func states(for name: String) throws -> [(String, PanelValue)] {
        let initial = try catalog(name).initialState
        let empty = PanelValue.object([:])
        switch name {
        case "todo.json":
            return [("empty", empty), ("partial", initial),
                    ("overflowing", checklist(done: 21, inProgress: 5, blocked: 9, pending: 40))]
        case "e2e-test-run.json":
            return [("empty", empty), ("partial", initial),
                    ("overflowing", tests(passed: 120, failed: 30, running: 12, pending: 38))]
        default:
            let long = String(repeating: "Synthetic stage text that keeps going ", count: 8)
            let overflowing = PanelValue.object(["task": .object([
                "stage": .string(long), "fraction": .number(0.999), "downloadedGiB": .number(123_456_789.25),
                "remainingGiB": .number(987_654_321), "etaMinutes": .number(99_999), "bestConfiguration": .string(long),
                "bestLatencyMs": .number(1_234_567.891), "completed": .number(4), "durationHours": .number(99_999.9),
                "requestsPerMinute": .number(123_456_789), "errorRatePercent": .number(99.99)])])
            return [("empty", empty), ("partial", initial), ("overflowing", overflowing)]
        }
    }

    static func content(_ fixture: PanelFixture, state: PanelValue, needs: SessionCardNeeds? = nil,
                        pill: SessionCardPill = SessionCardPill(text: "Updated 12s ago", tone: .live),
                        stateValue: PanelTaskState = .running, acknowledge: Bool = false) -> SessionCardContent {
        SessionCardContent(id: fixture.name, title: fixture.title, digest: SessionCardDigest(fixture: fixture, state: state),
                           pill: pill, state: stateValue, needs: needs, needsAcknowledgement: acknowledge,
                           outcome: acknowledge ? "Ended 11:02 without a result" : nil)
    }

    static let needs = SessionCardNeeds(count: 1, question: "Retry the failed test against the sandbox gateway?",
                                        blocking: true)
}
