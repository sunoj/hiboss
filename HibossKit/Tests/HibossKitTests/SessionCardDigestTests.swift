// Shape detection over the catalog examples and the pure card digests: checklist slot order,
// test-suite attention rows and counts, and dashes (never zeros) for missing values.
// Exports: SessionCardDigestTests. Dependencies: XCTest, HibossKit, SessionCardFixtures.

import XCTest
@testable import HibossKit

final class SessionCardDigestTests: XCTestCase {
    private typealias Fx = SessionCardFixtures

    func testShapeComesFromTheSpecOfEachCatalogExample() throws {
        let expected: [String: PanelCardShape] = [
            "todo.json": .checklist, "e2e-test-run.json": .testSuite, "download-progress.json": .progress,
            "benchmark-sweep.json": .series, "service-monitor.json": .monitor,
        ]
        for (name, shape) in expected { XCTAssertEqual(try Fx.catalog(name).cardShape, shape, name) }
        let set = try PanelFixtures.load()
        XCTAssertEqual(set.mixed.cardShape, .other, "a form is never a live shape")
        XCTAssertEqual(set.examples.first { $0.name == "research-intake.json" }?.cardShape, .other)
    }

    func testShapeNeverDependsOnTheData() throws {
        for name in Fx.catalogNames {
            let fixture = try Fx.catalog(name)
            for (variant, state) in try Fx.states(for: name) {
                XCTAssertEqual(SessionCardDigest(fixture: fixture, state: state).shape, fixture.cardShape,
                               "\(name) \(variant)")
            }
        }
    }

    func testChecklistSlotsAreBlockedThenInProgressThenPending() throws {
        let fixture = try Fx.catalog("todo.json")
        let digest = ChecklistDigest(fixture: fixture, state: Fx.checklist(done: 21, inProgress: 2, blocked: 3, pending: 5))
        XCTAssertEqual([digest.total, digest.done, digest.inProgress, digest.blocked, digest.pending], [31, 21, 2, 3, 5])
        XCTAssertEqual(digest.active.map(\.status), [.blocked, .blocked, .blocked, .inProgress, .inProgress]
            + Array(repeating: .pending, count: 5))
        XCTAssertEqual(digest.active.prefix(6).last?.title, "Pending step 0", "the next pending item fills slot 6")
        XCTAssertEqual(digest.hiddenCount(slots: 6), 4)
        XCTAssertFalse(digest.active.contains { $0.status == .done }, "done items are never listed")
        XCTAssertEqual(digest.rows.count, 31)
        XCTAssertEqual(digest.active.first?.note, "Waiting on 0x5EED review 0", "a blocked item keeps its reason")
        XCTAssertTrue(digest.active.filter { $0.status != .blocked }.allSatisfy { $0.note == nil })
        XCTAssertEqual(digest.stripActive.first?.status, .inProgress, "the strip lists in-progress items first")
    }

    func testChecklistParsesItsOwnWordsNotRowStatus() {
        XCTAssertEqual(ChecklistItemStatus(word: "Blocked"), .blocked)
        XCTAssertEqual(ChecklistItemStatus(word: " in progress "), .inProgress)
        XCTAssertEqual(ChecklistItemStatus(word: "Pending"), .pending)
        XCTAssertEqual(ChecklistItemStatus(word: "Done"), .done)
        XCTAssertEqual(ChecklistItemStatus(word: "done, to review"), .other)
        XCTAssertEqual(ChecklistItemStatus.blocked.rowStatus, .needsYou, "blocked reads as Signal on the bar only")
    }

    func testTestSuiteListsFailedThenRunningAndCountsFromTheFixtureMetrics() throws {
        let fixture = try Fx.catalog("e2e-test-run.json")
        let digest = TestSuiteDigest(fixture: fixture, state: fixture.initialState)
        XCTAssertEqual([digest.passed, digest.failed, digest.running, digest.pending, digest.total], [2, 1, 1, 0, 4])
        XCTAssertEqual(digest.attention.map(\.name), ["Declined card recovery", "Refund confirmation"])
        XCTAssertEqual(digest.attention.first?.duration, "19s")
        let large = TestSuiteDigest(fixture: fixture, state: Fx.tests(passed: 18, failed: 1, running: 3, pending: 6))
        XCTAssertEqual([large.passed, large.failed, large.running, large.pending, large.total], [18, 1, 3, 6, 28])
        XCTAssertEqual(large.attention.map(\.status), [.failed, .running, .running, .running])
    }

    func testMissingValuesReadAsDashesNeverZero() throws {
        let progress = SessionCardDigest(fixture: try Fx.catalog("download-progress.json"), state: .object([:]))
        guard case let .progress(digest) = progress else { return XCTFail("progress shape") }
        XCTAssertNil(digest.fraction)
        XCTAssertEqual(digest.metrics.map(\.value), ["—", "—", "—"])
        let fixture = try Fx.catalog("service-monitor.json")
        let withGap = PanelValue.object(["task": .object(["latencySeries": .array([.null])])])
        let monitor = SessionCardDigest(fixture: fixture, state: withGap)
        XCTAssertEqual(PanelDashboardContent(fixture: fixture, state: .object([:])).series?.values, [])
        guard case let .monitor(watch) = monitor else { return XCTFail("monitor shape") }
        XCTAssertEqual(watch.metrics.map(\.value), ["—", "—", "—"])
        XCTAssertEqual(watch.series?.values.filter { $0 == nil }.count, 1, "a gap stays a gap")
    }

    func testMonitorStageIsNeverTheProducersFreshnessText() throws {
        let fixture = try Fx.catalog("service-monitor.json")
        guard case let .monitor(digest) = SessionCardDigest(fixture: fixture, state: fixture.initialState) else {
            return XCTFail("monitor shape")
        }
        XCTAssertEqual(digest.stage, "Watching production image API")
        XCTAssertEqual(digest.metrics.map(\.text), [(19.4).formatted() + " hours", (842.0).formatted() + " req/min",
                                                    (0.18).formatted() + " %"])
    }

    func testSeriesKeepsTheAuthoredDenominator() throws {
        let fixture = try Fx.catalog("benchmark-sweep.json")
        guard case let .series(digest) = SessionCardDigest(fixture: fixture, state: fixture.initialState) else {
            return XCTFail("series shape")
        }
        XCTAssertEqual(digest.headline?.text, "4 workers")
        XCTAssertEqual(digest.denominator?.text, "4 of 4")
        XCTAssertEqual(digest.series?.isBar, true)
    }

    func testAccessibilityLabelSpeaksTheChecklist() throws {
        let fixture = try Fx.catalog("todo.json")
        let content = Fx.content(fixture, state: Fx.checklist(done: 21, inProgress: 2, blocked: 3, pending: 5))
        XCTAssertEqual(SessionCardAccessibility.label(for: content),
                       "Work checklist, Running, 21 of 31 done, 2 in progress, 3 blocked, 5 pending, Updated 12s ago")
    }

    func testPillToneHasAGlyphForEveryState() {
        let tones: [(PanelFreshnessPhrase, SessionCardPillTone)] = [
            (.updated(.distantPast), .live), (.quiet(since: .distantPast), .stale), (.asOf(.distantPast), .stale),
            (.waitingForFirstUpdate(published: nil), .waiting), (.paused(nil), .paused),
            (.ended(.lost, nil), .lost), (.ended(.completed, nil), .done), (.ended(.failed, nil), .failed),
            (.ended(.cancelled, nil), .cancelled),
        ]
        for (phrase, tone) in tones { XCTAssertEqual(SessionCardPill.tone(for: phrase), tone) }
        XCTAssertEqual(Set(tones.map(\.1.symbol)).count, 8, "each tone has its own glyph")
    }

    func testCountedCardStringsUsePluralVariations() throws {
        let url = try XCTUnwrap(kitResourceBundle.url(forResource: "en", withExtension: "lproj"))
        let english = try XCTUnwrap(Bundle(url: url))
        func counted(_ key: String, _ count: Int) -> String {
            String(format: english.localizedString(forKey: key, value: nil, table: nil), locale: Locale(identifier: "en"), count)
        }
        XCTAssertEqual(counted("%lld needs you", 1), "1 needs you")
        XCTAssertEqual(counted("%lld needs you", 2), "2 need you")
        XCTAssertEqual(counted("%lld live cards", 1), "1 live card")
        XCTAssertEqual(counted("+%lld more live cards", 3), "+3 more live cards")
    }
}
