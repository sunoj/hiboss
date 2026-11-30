// Opt-in render evidence for the bot-channel views: set HIBOSS_RENDER_DIR to write PNGs of the
// rows and the fill chart card in light and dark at iPhone (393) and wide (900) widths.
// Without the variable the test is skipped. Synthetic data only.
// Dependencies: XCTest, SwiftUI ImageRenderer, ImageIO, HibossKit and BotFixtures.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import HibossKit

@MainActor
final class BotChannelRenderTests: XCTestCase {
    private typealias Fx = BotFixtures

    private var directory: URL? {
        ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func testRendersRowsAndChartStates() throws {
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to write bot-channel renders")
        let rows = BotEventGrouping.items(Fx.events([
            Fx.started("s1", at: "2026-11-30T13:29:00Z", network: "Arbitrum (42161)"),
            Fx.gasWarning("w1", at: "2026-11-30T13:50:00Z", network: "Arbitrum (42161)", balance: "0.01402"),
            Fx.gasWarning("w2", at: "2026-11-30T14:05:00Z", network: "Arbitrum (42161)", balance: "0.01250"),
            Fx.gasWarning("w3", at: "2026-11-30T14:20:00Z", network: "Arbitrum (42161)"),
        ]), calendar: Fx.utc)
        let fills = BotEventGrouping.items(Fx.events([
            Fx.fill("f1", at: "2026-11-30T10:05:00Z", net: "$0.0277", tail: "0cc3"),
            Fx.fill("f2", at: "2026-11-30T13:47:00Z", network: "Arbitrum", pair: "USDC/WETH", provider: "beta",
                    net: "$0.0888", tail: "0bb2"),
            Fx.fill("f3", at: "2026-11-30T14:12:00Z", tail: "0aa1"),
        ]), calendar: Fx.utc)
        guard case let .event(warning) = rows[0], case let .event(status) = rows[1],
              case let .fills(fillGroup) = fills[0] else { return XCTFail("unexpected grouping") }
        XCTAssertEqual(warning.count, 3)

        for scheme in [ColorScheme.light, .dark] {
            let palette = BotChannelPalette.standard(for: scheme)
            for (width, layout, style) in [(CGFloat(393), BotRowLayout.compact, FillChartStyle.compact),
                                           (900, .wide, .wide)] {
                let views: [(String, AnyView)] = [
                    ("status-collapsed", AnyView(BotEventRow(group: status, palette: palette, layout: layout,
                                                             isExpanded: .constant(false)))),
                    ("status-expanded", AnyView(BotEventRow(group: status, palette: palette, layout: layout,
                                                            isExpanded: .constant(true)))),
                    ("warning-x3", AnyView(BotEventRow(group: warning, palette: palette, layout: layout,
                                                       isExpanded: .constant(false)))),
                    ("fills-group", AnyView(BotFillsGroupRow(group: fillGroup, palette: palette, layout: layout,
                                                             isExpanded: .constant(false)))),
                    ("fills-group-expanded", AnyView(BotFillsGroupRow(group: fillGroup, palette: palette,
                                                                      layout: layout, isExpanded: .constant(true)))),
                    ("chart-data", chart(.loaded(Self.chart(fills: true)), style, palette)),
                    ("chart-empty", chart(.loaded(Self.chart(fills: false)), style, palette)),
                    ("chart-error", chart(.failed, style, palette)),
                ]
                for (name, view) in views {
                    try render(view, name: "\(name)-\(Int(width))-\(scheme == .dark ? "dark" : "light")",
                               width: width, scheme: scheme)
                }
            }
        }
    }

    private func chart(_ state: FillChartLoadState, _ style: FillChartStyle, _ palette: BotChannelPalette) -> AnyView {
        AnyView(FillChartView(state: state, style: style, palette: palette,
                              now: ISO8601DateFormatter().date(from: "2026-11-30T15:00:00Z"), onRetry: {}))
    }

    private func render(_ view: AnyView, name: String, width: CGFloat, scheme: ColorScheme) throws {
        let ground = scheme == .dark ? Color(red: 0.055, green: 0.059, blue: 0.071) : Color(red: 0.949, green: 0.953, blue: 0.961)
        let content = view.padding(16).frame(width: width).background(ground).environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage, name)
        XCTAssertGreaterThan(image.height, 40, name)
        guard let directory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), name)
    }

    /// 24 synthetic hours ending 2026-11-30T14; `fills: false` is a channel quiet for 3 days.
    static func chart(fills: Bool) -> FillChart {
        let counts = [0, 0, 1, 0, 0, 0, 2, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 3, 0, 1, 0, 0, 2, 0]
        let buckets = counts.enumerated().map { index, count in
            let hour = (15 + index) % 24
            let day = index < 9 ? 29 : 30
            let net: Int64 = fills ? Int64(count) * 383 : 0
            return FillChart.Bucket(hour: String(format: "2026-11-%02dT%02d", day, hour), fills: fills ? count : 0,
                                    priced: fills ? max(0, count - (index == 17 ? 1 : 0)) : 0, netUnits: net)
        }
        let providers = fills ? [FillChart.Provider(provider: "alpha", priced: 7, fills: 7, netUnits: 2_611),
                                 FillChart.Provider(provider: "beta", priced: 3, fills: 4, netUnits: 1_599)] : []
        let last = ISO8601DateFormatter().date(from: fills ? "2026-11-30T13:00:00Z" : "2026-11-27T09:00:00Z")
        return FillChart(buckets: buckets, providers: providers, lastFillAt: last)
    }
}
