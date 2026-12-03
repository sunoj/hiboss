// Exercises the Home Screen widget against server-shaped panel details and checkpoint reads.
// Captures the widget families from the actual widget view for visual verification.

import HibossKit
import SwiftUI
import XCTest
@testable import HiBoss

@MainActor
final class PanelChartWidgetTests: XCTestCase {
    func testWidgetLoadsAGraphAndPreservesCheckpointTime() async throws {
        let api = DemoSessionCardsAPI()
        let reading = try await PanelWidgetReading.load(id: "demo-cards-monitor", api: api)
        guard case let .series(values, _) = reading.chart else { return XCTFail("Expected real chart readings") }
        XCTAssertEqual(values.last, 193)
        XCTAssertEqual(reading.value, "193 ms")
        XCTAssertEqual(reading.label, "Observed p95 latency over the last hour")
        XCTAssertNotNil(reading.observed)
        try capture(reading, width: 338, height: 158, name: "widget-medium")
    }

    func testCompletedChecklistRendersTheObservedRows() async throws {
        let id = "demo-cards-checklist"
        let card = DemoSessionCards.Card(id: id, example: "todo", title: "Release checks",
                                         state: "completed", order: 0, endedMinutesAgo: 1)
        let detail = try DemoSessionCards.detail(card, preference: nil)
        let rows: [PanelValue] = ["Package", "Publish"].map {
            .object(["title": .string($0), "status": .string("Done")])
        }
        let snapshot = PanelRelaySnapshot(panelID: id, definitionRevision: 1, epoch: "test", sequence: 5,
            task: .object(["items": .array(rows), "fraction": .number(0.5)]), lastObservedAt: "2026-12-03T03:37:00Z")
        let reading = try PanelWidgetReading(detail: detail, snapshot: snapshot)
        XCTAssertEqual(reading.value, "2/2")
        XCTAssertEqual(reading.chart, .rows([.done, .done]))
        XCTAssertEqual(reading.observed, panelDate(snapshot.lastObservedAt))
        try capture(reading, width: 158, height: 158, name: "widget-small")
    }

    func testDesktopChartTracksNewBoundReadingsAndKeepsGaps() async throws {
        let id = "demo-cards-monitor"
        let original = try await DemoSessionCardsAPI().fetchPanel(id)
        var metadata = try object(original.metadata)
        var definition = try object(original.definition)
        let props: [String: Any] = ["label": "Latency", "unit": "ms", "values": ["$state": "/task/samples"]]
        definition["spec"] = ["root": "plot", "elements": [
            "plot": ["type": "LineChart", "props": props, "children": []] as [String: Any]
        ]] as [String: Any]
        metadata["definition"] = definition
        let data = try JSONSerialization.data(withJSONObject: metadata)
        let detail = try JSONDecoder().decode(PanelDetail.self, from: data)
        for (sequence, values) in [[12.0, nil, 18.0], [18.0, 19.0]].enumerated() {
            let task = PanelValue.object(["samples": .array(values.map { $0.map(PanelValue.number) ?? .null })])
            let snapshot = PanelRelaySnapshot(panelID: id, definitionRevision: 1, epoch: "test",
                                              sequence: sequence, task: task)
            let reading = try PanelWidgetReading(detail: detail, snapshot: snapshot)
            XCTAssertEqual(reading.chart, .series(values, isBar: false))
            XCTAssertEqual(reading.value, sequence == 0 ? "18 ms" : "19 ms")
            XCTAssertEqual(reading.label, "Latency")
        }
    }

    private func object(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testDoesNotMixSnapshotsFromDifferentPanelsOrDefinitions() async throws {
        let id = "demo-cards-checklist"
        let detail = try await DemoSessionCardsAPI().fetchPanel(id)
        for (panel, revision) in [(id, 2), ("another", 1)] {
            let snapshot = PanelRelaySnapshot(panelID: panel, definitionRevision: revision, epoch: nil,
                                              sequence: 0, task: .null)
            XCTAssertThrowsError(try PanelWidgetReading(detail: detail, snapshot: snapshot))
        }
    }

    func testWidgetDeepLinkAcceptsOnlyOneSafePanelID() throws {
        let url = try XCTUnwrap(PanelWidgetLink.url(for: "panel_abc-123"))
        XCTAssertEqual(PanelWidgetLink.panelID(in: url), "panel_abc-123")
        for invalid in ["hiboss://panel?id=../other", "hiboss://panel?id=x&id=y",
                        "hiboss://panel?id=", "https://panel?id=x", "hiboss://panel/sub?id=x"] {
            XCTAssertNil(PanelWidgetLink.panelID(in: try XCTUnwrap(URL(string: invalid))))
        }
    }

    func testLargeWidgetFollowsCurrentCardWithoutSelectionAndHandsOff() async throws {
        let a = try card("demo-cards-monitor", time: 20)
        let b = try card("demo-cards-checklist", time: 10)
        let latest = try card("demo-cards-checklist", time: 30)
        let ended = try card("demo-cards-monitor", time: 50, state: "completed")
        let list = [b.metadata, a.metadata]
        let selected = try await PanelWidgetReading.current(api: CurrentChartAPI(list, details: [b, a]))
        let reading = try XCTUnwrap(selected)
        XCTAssertEqual(reading.panelID, a.metadata.id)
        XCTAssertEqual(reading.value, "193 ms")
        try capture(reading, width: 338, height: 354, name: "widget-large", large: true)
        for (index, details) in [([latest.metadata, a.metadata], [a, latest]), (list, [ended, b])] {
            let next = try await PanelWidgetReading.current(api: CurrentChartAPI(index, details: details))
            XCTAssertEqual(next?.panelID, b.metadata.id)
        }
    }

    func testAutomaticWidgetSkipsArchivedPausedMissingAndChartlessCards() async throws {
        let monitor = try card("demo-cards-monitor", time: 15)
        var archived = monitor.metadata
        archived.preference.placement = .archived
        let paused = try card("demo-cards-tests", time: 50, state: "paused")
        let empty = try card("demo-cards-checklist", time: 40, chartless: true)
        let gone = try card("missing-card", time: 60)
        let available = try card("demo-cards-monitor", time: 10)
        let others = [gone.metadata, empty.metadata, paused.metadata]
        let api = CurrentChartAPI(others + [available.metadata], details: [empty, paused, available])
        let reading = try await PanelWidgetReading.current(api: api)
        XCTAssertEqual(reading?.panelID, available.metadata.id)
        let none = try await PanelWidgetReading.current(api: CurrentChartAPI(others + [archived],
                                                                              details: [empty, monitor]))
        XCTAssertNil(none)
    }

    private func card(_ id: String, time: TimeInterval, state: String = "running",
                      chartless: Bool = false) throws -> PanelDetail {
        let example = DemoSessionCards.card(id)?.example ?? "service-monitor"
        let title = DemoSessionCards.card(id)?.title ?? id
        let card = DemoSessionCards.Card(id: id, example: example, title: title, state: state, order: 0)
        let detail = try DemoSessionCards.detail(card, preference: nil,
                                                 now: Date(timeIntervalSince1970: time + 1_800_000_000))
        guard chartless else { return detail }
        var metadata = try object(detail.metadata)
        var definition = try object(detail.definition)
        definition["spec"] = ["root": "note", "elements": [
            "note": ["type": "Text", "props": ["text": "Waiting"], "children": []]
        ]]
        metadata["definition"] = definition
        let bytes = try JSONSerialization.data(withJSONObject: metadata)
        return try JSONDecoder().decode(PanelDetail.self, from: bytes)
    }

    private func capture(_ reading: PanelWidgetReading, width: CGFloat, height: CGFloat, name: String,
                         large: Bool = false) throws {
        let entry = PanelChartEntry(date: .now, panelID: "test", reading: reading)
        let view = PanelChartWidgetView(entry: entry, large: large).padding(14)
            .frame(width: width, height: height)
            .foregroundStyle(.black).background(.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let picture = try XCTUnwrap(renderer.uiImage)
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}


private struct CurrentChartAPI: PanelsServing {
    let list: [PanelMetadata]
    let details: [String: PanelDetail]
    let base = DemoSessionCardsAPI()

    init(_ list: [PanelMetadata], details: [PanelDetail]) {
        self.list = list
        self.details = Dictionary(uniqueKeysWithValues: details.map { ($0.metadata.id, $0) })
    }

    func fetchPanels() async throws -> [PanelMetadata] { list }

    func fetchPanel(_ id: String) async throws -> PanelDetail {
        guard let detail = details[id] else {
            throw HibossAPIError.requestFailed(status: 404, message: "Missing")
        }
        return detail
    }

    func fetchPanelState(_ id: String) async throws -> PanelRelaySnapshot {
        try await base.fetchPanelState(id)
    }

    func updatePanelPreference(_ id: String, command: PanelPreferenceCommand) async throws
        -> PanelPreference {
        throw HibossAPIError.invalidResponse
    }
}
