// Opt-in render evidence for the bot-channel views: set HIBOSS_RENDER_DIR to write PNGs in light
// and dark at iPhone (393) and wide (900) widths: single rows (a record line opened to its full
// embed), and channel stacks (chart cards over
// rows) for deploy-bot (two templates), billing-bot, a count-only template, a quiet chart, a load
// error and the alerts-only bot. Without the variable the test is skipped. Synthetic data only.
// Dependencies: XCTest, SwiftUI ImageRenderer, ImageIO, HibossKit, BotFixtures, RecordChartFixtures.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import HibossKit

@MainActor
final class BotChannelRenderTests: XCTestCase {
    private typealias Fx = BotFixtures
    private typealias Charts = RecordChartFixtures

    private var directory: URL? {
        ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private var deployMessages: [HistoryMessage] {
        [Fx.deployStarted("s1", at: "2026-11-30T14:18:00Z", service: "api"),
         Fx.deploy("d1", at: "2026-11-30T13:58:00Z", service: "worker", build: "#1285", seconds: 51),
         Fx.deploy("d2", at: "2026-11-30T14:05:00Z", service: "web", build: "#1286", seconds: 38),
         Fx.deploy("d3", at: "2026-11-30T14:12:00Z"),
         Fx.deployFailed("x1", at: "2026-11-30T11:20:00Z"),
         Fx.diskWarning("w1", at: "2026-11-30T12:50:00Z", host: "db-1", usage: "91%"),
         Fx.diskWarning("w2", at: "2026-11-30T13:05:00Z", host: "db-1", usage: "93%"),
         Fx.diskWarning("w3", at: "2026-11-30T13:20:00Z", host: "db-1", usage: "95%")]
    }

    private var billingMessages: [HistoryMessage] {
        [Fx.invoice("i1", at: "2026-11-30T13:41:00Z", customer: "Blue Fern Co.", plan: "Starter", cents: 900, number: "INV-20416"),
         Fx.invoice("i2", at: "2026-11-30T14:02:00Z", customer: "Northwind Labs", plan: "Team", cents: 14_900, number: "INV-20417"),
         Fx.invoice("i3", at: "2026-11-30T14:16:00Z"),
         Fx.payoutLow("p1", at: "2026-11-30T13:55:00Z", network: "Arbitrum (42161)")]
    }

    private var alertMessages: [HistoryMessage] {
        [Fx.diskWarning("w1", at: "2026-11-30T12:50:00Z", host: "db-1", usage: "91%"),
         Fx.diskWarning("w2", at: "2026-11-30T13:05:00Z", host: "db-2", usage: "96%"),
         Fx.message("u1", at: "2026-11-30T14:41:00Z", cards: [],
                    text: "API latency above 2 s on /v1/sessions for 5 minutes", priority: "high", agent: "uptime-watch")]
    }

    private var invoiceTemplate: BotRecordTemplate { RecordChartFixtures.invoices.template }

    func testRendersChannelsAndRows() throws {
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to write bot-channel renders")
        let scenes: [(String, [HistoryMessage], RecordChartLoadState)] = [
            ("deploy", deployMessages, .loaded([Charts.deploys])),
            ("billing", billingMessages, .loaded([Charts.invoices])),
            ("both", deployMessages, .loaded([Charts.deploys, Charts.failedDeploys])),
            ("count-only", deployMessages, .loaded([Charts.failedDeploys])),
            ("quiet", deployMessages, .loaded([Charts.quietDeploys, Charts.neverRecorded])),
            ("error", deployMessages, .failed),
            ("alerts-only", alertMessages, .loaded([])),
        ]
        for scheme in [ColorScheme.light, .dark] {
            let palette = BotChannelPalette.standard(for: scheme)
            for (width, layout) in [(CGFloat(393), BotRowLayout.compact), (900, .wide)] {
                for (name, messages, state) in scenes {
                    let view = channel(messages, state: state, layout: layout, palette: palette)
                    try render(view, name: "channel-\(name)-\(Int(width))-\(scheme == .dark ? "dark" : "light")",
                               width: width, scheme: scheme)
                }
                try renderRows(palette: palette, layout: layout, width: width, scheme: scheme)
            }
        }
    }

    /// The screen's stack: chart cards (the first open, the rest folded on iPhone), then the rows.
    private func channel(_ messages: [HistoryMessage], state: RecordChartLoadState, layout: BotRowLayout,
                         palette: BotChannelPalette) -> AnyView {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: messages)
        timeline.update(templates: state.templates ?? [])
        let rows = timeline.items
        return AnyView(VStack(alignment: .leading, spacing: 8) {
            RecordChartView(state: state, style: layout == .wide ? .wide : .compact, palette: palette,
                            folds: .constant([:]), now: Charts.now, onRetry: {})
            ForEach(rows) { item in
                switch item {
                case let .event(group):
                    BotEventRow(group: group, palette: palette, layout: layout, isExpanded: .constant(false))
                case let .records(group):
                    BotRecordsGroupRow(group: group, palette: palette, layout: layout, isExpanded: .constant(false),
                                       expandedRecords: .constant([]))
                }
            }
        })
    }

    private func renderRows(palette: BotChannelPalette, layout: BotRowLayout, width: CGFloat,
                            scheme: ColorScheme) throws {
        let rows = BotEventGrouping.items(Fx.events(deployMessages), calendar: Fx.utc)
        guard let status = rows.compactMap({ if case let .event(group) = $0, group.latest.kind == .status { group } else { nil } }).first
        else { return XCTFail("no status row") }
        let records = BotEventGrouping.items(Fx.events(billingMessages), templates: [Fx.invoices: invoiceTemplate],
                                             calendar: Fx.utc)
        guard case let .records(invoices) = records.first(where: { $0.kind == .record }) else {
            return XCTFail("no records row")
        }
        guard let alert = rows.compactMap({ if case let .event(group) = $0, group.latest.kind == .alert { group } else { nil } }).first
        else { return XCTFail("no alert row") }
        try renderHandled(alert, palette: palette, layout: layout, width: width, scheme: scheme)
        let views: [(String, AnyView)] = [
            ("records-line-expanded", AnyView(BotRecordsGroupRow(group: invoices, palette: palette, layout: layout,
                                                                 isExpanded: .constant(false),
                                                                 expandedRecords: .constant(["i2#0"])))),
            ("status-collapsed", AnyView(BotEventRow(group: status, palette: palette, layout: layout,
                                                     isExpanded: .constant(false)))),
            ("status-expanded", AnyView(BotEventRow(group: status, palette: palette, layout: layout,
                                                    isExpanded: .constant(true)))),
        ]
        for (name, view) in views {
            try render(view, name: "\(name)-\(Int(width))-\(scheme == .dark ? "dark" : "light")", width: width, scheme: scheme)
        }
    }

    /// An alert row before and after "Handled": the same height, so nothing below it moves.
    private func renderHandled(_ alert: BotFoldGroup, palette: BotChannelPalette, layout: BotRowLayout,
                               width: CGFloat, scheme: ColorScheme) throws {
        var heights: [Int] = []
        for handled in [false, true] {
            let row = BotEventRow(group: alert, palette: palette, layout: layout, isExpanded: .constant(false),
                                  handling: BotRowHandling(isHandled: handled, onMark: {}, onUndo: {}))
            let name = "alert-\(handled ? "handled" : "unhandled")-\(Int(width))-\(scheme == .dark ? "dark" : "light")"
            heights.append(try render(AnyView(row), name: name, width: width, scheme: scheme))
        }
        XCTAssertEqual(heights[0], heights[1], "marking an alert handled keeps the row's height")
    }

    @discardableResult
    private func render(_ view: AnyView, name: String, width: CGFloat, scheme: ColorScheme) throws -> Int {
        let ground = scheme == .dark ? Color(red: 0.055, green: 0.059, blue: 0.071) : Color(red: 0.949, green: 0.953, blue: 0.961)
        let content = view.padding(16).frame(width: width).background(ground).environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage, name)
        XCTAssertGreaterThan(image.height, 40, name)
        guard let directory else { return image.height }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), name)
        return image.height
    }
}
