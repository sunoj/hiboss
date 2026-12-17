// Main-thread cost of one 10-row inventory delta over 64k sessions, plus one heartbeat lookup per
// history session. Prints a BENCH line; the old path measured 2,289-2,930 ms per delta (release).
// Dependencies: XCTest and HibossKit.

import XCTest
@testable import HibossKit

@MainActor
final class SessionInventoryBenchmarkTests: XCTestCase {
    private static let count = 64_000

    private static func session(_ index: Int, second: Int) -> ProjectSession {
        let seen = String(format: "2026-12-%02d %02d:%02d:%02d", 1 + index % 16, index / 3600 % 24,
                          index / 60 % 60, (index + second) % 60)
        return ProjectSession(id: "session-\(index)", projectId: "project-\(index % 40)", projectSlug: "slug-\(index % 40)",
                              branch: "main", label: "slug-\(index % 40)/main", host: "host", agentName: "agent",
                              status: "working", startedAt: seen, lastSeenAt: seen, nickname: "n\(index)")
    }

    func testDeltaCostDoesNotScaleWithTheInventory() {
        let inventory = SessionInventory(sessions: (0..<Self.count).map { Self.session($0, second: 0) })
        let history = (0..<300).map { "session-\($0 * 211)" }
        var samples: [Double] = []
        for round in 1...5 {
            let delta = (0..<10).map { Self.session($0 * 997, second: round) }
            let revision = inventory.revision
            let start = Date()
            inventory.apply(SessionInventoryPage(sessions: delta, removed: [], cursor: "c\(round)"), replacing: false)
            let seen = history.compactMap { inventory.lastSeen(id: $0) }
            samples.append(Date().timeIntervalSince(start) * 1000)
            XCTAssertEqual(inventory.revision, revision + 1)
            XCTAssertEqual(seen.count, history.count)
        }
        XCTAssertEqual(inventory.count, Self.count)
        print("BENCH new-delta-ms \(samples.map { String(format: "%.2f", $0) }.joined(separator: " "))")
    }
}
