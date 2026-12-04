// Opt-in render evidence for superseded attempts: set HIBOSS_RENDER_DIR to write PNGs of wall
// cards (a superseded failure, its running successor, a current failure), the detail header and
// the session's earlier-cards list. Without the variable the test is skipped.
// Dependencies: XCTest, SwiftUI, ImageIO, HibossKit panel views, PanelSupersedeTests.Attempt.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import HibossKit

@MainActor
final class PanelSupersedeRenderTests: XCTestCase {
    typealias Attempt = PanelSupersedeTests.Attempt

    func testRenderSupersededAttemptsForReview() throws {
        let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"]
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to render superseded attempts")
        let today = ISODate.string(from: Calendar.current.startOfDay(for: .now).addingTimeInterval(10 * 3600))
        let model = PanelsModel(demoMode: false, autoload: false)
        model.clockTask?.cancel()
        model.tiles = try [
            Attempt(id: "try-2", state: .failed, created: today, ended: today, result: "Release gate failed"),
            Attempt(id: "try-3", state: .running, created: ISODate.string(from: .now)),
            Attempt(id: "other", state: .failed, task: "deploy", created: today, ended: today,
                    result: "Deploy failed"),
        ].enumerated().map { try PanelSupersedeTests.tile($1, order: $0) }
        for tile in model.tiles {
            let card = PanelDashboardCard(tile: tile, freshness: model.freshness(for: tile), pendingCount: 0,
                                          clock: { .now }, open: {})
            try write(card, name: "wall-card-\(tile.id)", width: 360, to: directory!)
            try write(header(tile, model: model), name: "detail-header-\(tile.id)", width: 360, to: directory!)
        }
        let rows = model.tiles.filter { $0.lifecycle.taskState.isEnded }.map {
            SessionEarlierRow(tile: $0, freshness: model.freshness(for: $0), now: .now)
        }
        try write(SessionEarlierCardsList(rows: rows, palette: .standard(for: .light), onOpen: { _ in }),
                  name: "earlier-cards", width: 360, to: directory!)
    }

    private func header(_ tile: PanelTile, model: PanelsModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: tile.id).font(.title3.bold())
            PanelFreshnessLabel(freshness: model.freshness(for: tile), clock: { .now }).font(.caption)
            PanelOutcomeView(tile: tile)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func write(_ view: some View, name: String, width: CGFloat, to directory: String) throws {
        let content = view.padding(16).frame(width: width).background(Color(red: 0.949, green: 0.953, blue: 0.961))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage, name)
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let target = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(target), name)
    }
}
