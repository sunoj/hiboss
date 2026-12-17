// Renders the native displays off screen, in light and dark, at phone and detail-pane widths,
// including the catalog v3 reference card.
// Exports: PanelNativeDisplayRenderTests. Writes PNGs when HIBOSS_PANEL_SHOTS names a folder;
// HIBOSS_PANEL_DOC adds a publication from disk (such as a live card) to the examples.
// Dependencies: SwiftUI ImageRenderer, ImageIO, XCTest, PanelFixture, PanelStore and PanelRenderer.

import ImageIO
import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class PanelNativeDisplayRenderTests: XCTestCase {
    func testDisplayElementsRenderInBothAppearancesAtPhoneAndDesktopWidths() throws {
        var fixtures = try PanelExampleFixtures.load().filter { fixture in
            fixture.spec.elements.values.contains { ["Table", "LineChart", "BarChart", "Distribution"].contains($0.type) }
        }
        fixtures.append(try PanelFixture(name: "fleet-monitor-v3", data: Data(contentsOf: Self.v3Example)))
        if let path = ProcessInfo.processInfo.environment["HIBOSS_PANEL_DOC"] {
            fixtures.append(try PanelFixture(name: "doc", data: Data(contentsOf: URL(fileURLWithPath: path))))
        }
        XCTAssertFalse(fixtures.isEmpty)
        for fixture in fixtures {
            let store = PanelStore(fixture: fixture)
            for width in [390.0, 690.0] {
                for scheme in [ColorScheme.light, .dark] {
                    let view = PanelRenderer(spec: fixture.spec, store: store, mode: .preview)
                        .padding(20).frame(width: width)
                        .background(scheme == .dark ? Color(white: 0.1) : Color.white)
                        .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    let image = try XCTUnwrap(renderer.cgImage, fixture.name)
                    XCTAssertGreaterThan(image.height, 200, "\(fixture.name) rendered \(image.height) px high")
                    try write(image, name: "\(fixture.name)-\(Int(width))-\(scheme == .dark ? "dark" : "light")")
                }
            }
        }
    }

    func testTileChartsBridgeGapsInBothAppearances() throws {
        let values: [Double?] = [4, 6, 5, nil, nil, 7, 8, nil, 6, 9]
        let palette = PanelMiniChartPalette(done: .green, failed: .red, active: .blue, needsYou: .orange, other: .gray)
        let views: [(String, AnyView)] = [
            ("tile-chart", AnyView(PanelDashboardChart(
                series: PanelDashboardSeries(label: "Throughput", unit: "MB/s", values: values, isBar: false),
                accent: .cyan))),
            ("mini-chart", AnyView(PanelMiniChartView(chart: .series(values, isBar: false), tint: .blue, palette: palette))),
        ]
        for (name, view) in views {
            for scheme in [ColorScheme.light, .dark] {
                let renderer = ImageRenderer(content: view.padding(16).frame(width: 320)
                    .background(scheme == .dark ? Color(white: 0.1) : Color.white).environment(\.colorScheme, scheme))
                renderer.scale = 2
                let image = try XCTUnwrap(renderer.cgImage, name)
                XCTAssertGreaterThan(image.height, 40, name)
                try write(image, name: "\(name)-\(scheme == .dark ? "dark" : "light")")
            }
        }
    }

    /// The catalog v3 reference publication shared with panel-runtime and the server.
    nonisolated static let v3Example = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../panel-runtime/fixtures/examples/fleet-monitor.json").standardized

    private func write(_ image: CGImage, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_PANEL_SHOTS"] else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name + ".png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
