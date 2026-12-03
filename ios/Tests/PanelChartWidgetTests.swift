// Exercises the Home Screen widget against server-shaped panel details and checkpoint reads.
// Captures both widget sizes from the actual widget view for visual verification.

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
        XCTAssertFalse(values.compactMap { $0 }.isEmpty)
        XCTAssertNotNil(reading.observed)
        try capture(reading, width: 338, height: 158, name: "widget-medium")
    }

    func testCompletedChecklistRendersTheObservedRows() async throws {
        let api = DemoSessionCardsAPI()
        let id = "demo-cards-checklist"
        let detail = try await api.fetchPanel(id)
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

    private func capture(_ reading: PanelWidgetReading, width: CGFloat, height: CGFloat, name: String) throws {
        let entry = PanelChartEntry(date: .now, panelID: "test", reading: reading)
        let view = PanelChartWidgetView(entry: entry).padding(14).frame(width: width, height: height)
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
