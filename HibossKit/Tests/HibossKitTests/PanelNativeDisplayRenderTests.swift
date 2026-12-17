// Renders the native Table and charts off screen, in light and dark, at phone and desktop widths.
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
            fixture.spec.elements.values.contains { ["Table", "LineChart", "BarChart"].contains($0.type) }
        }
        if let path = ProcessInfo.processInfo.environment["HIBOSS_PANEL_DOC"] {
            fixtures.append(try PanelFixture(name: "doc", data: Data(contentsOf: URL(fileURLWithPath: path))))
        }
        XCTAssertFalse(fixtures.isEmpty)
        for fixture in fixtures {
            let store = PanelStore(fixture: fixture)
            for width in [390.0, 640.0] {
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

    private func write(_ image: CGImage, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_PANEL_SHOTS"] else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name + ".png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
