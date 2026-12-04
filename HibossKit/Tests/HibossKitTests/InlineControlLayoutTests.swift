// Inline controls keep their one-line labels at narrow widths: the row wraps instead of squeezing.
// Exports InlineControlLayoutTests; measures rendered heights with ImageRenderer, no live UI.
// HIBOSS_RENDER_DIR also writes the narrow alert row and the earlier-alerts banner as PNGs.
// Dependencies: XCTest, SwiftUI, ImageIO, HibossKit bot-channel views, BotFixtures.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import HibossKit

@MainActor
final class InlineControlLayoutTests: XCTestCase {
    /// The alert row from a narrow phone column: Copy address, Explorer and Handled share one line
    /// only when they fit. Squeezed labels broke into one syllable per line and added ~5 lines.
    func testAlertActionsWrapInsteadOfSqueezingTheirLabels() throws {
        let event = BotEvent(message: BotFixtures.payoutLow("p1", at: "2026-11-30T13:55:00Z", network: "Arbitrum (42161)"))
        let group = BotFoldGroup(id: "p1", events: [event])
        let palette = BotChannelPalette.standard(for: .light)
        func row() -> some View {
            BotEventRow(group: group, palette: palette, layout: .compact, isExpanded: .constant(false),
                        handling: BotRowHandling(isHandled: false, onMark: {}, onUndo: {}))
        }
        let wide = try height(of: row(), width: 700)
        let narrow = try height(of: row(), width: 300)
        XCTAssertLessThanOrEqual(narrow - wide, 60, "a narrow row adds at most one line of actions (\(wide) → \(narrow) pt)")
    }

    /// Three fixed-width items: one line when they fit, two lines when they do not, never squeezed.
    func testActionRowStacksItsTrailingControlWhenTheLineIsFull() throws {
        func row() -> some View {
            ActionRow(spacing: 8) {
                Color.red.frame(width: 120, height: 30)
                Color.green.frame(width: 120, height: 30)
            } trailing: {
                Color.blue.frame(width: 90, height: 30)
            }
        }
        XCTAssertEqual(try height(of: row(), width: 400), 30, accuracy: 0.5)
        XCTAssertEqual(try height(of: row(), width: 300), 68, accuracy: 0.5, "actions on one line, the trailing control below")
        XCTAssertEqual(try height(of: row(), width: 200), 106, accuracy: 0.5, "actions wrap onto their own lines")
    }

    /// An inline label reports its one-line width even when offered less: the container decides.
    func testInlineControlLabelKeepsItsOneLineWidth() throws {
        let label = Text(verbatim: "Copy address").inlineControlLabel()
        let ideal = try width(of: label, proposed: nil)
        XCTAssertEqual(try width(of: label, proposed: 30), ideal, accuracy: 0.5)
    }

    func testRenderNarrowAlertRowAndEarlierAlertsForReview() async throws {
        let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"]
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to render the narrow alert row")
        let messages = [BotFixtures.payoutLow("p1", at: ISODate.string(from: .now.addingTimeInterval(-600)),
                                              network: "Arbitrum (42161)"),
                        BotFixtures.payoutLow("p0", at: ISODate.string(from: .now.addingTimeInterval(-3 * 86_400)),
                                              network: "Arbitrum (42161)")]
        let events = BotFixtures.events(messages)
        let store = ChannelAlertsStore(api: LocalChannelAlertsService(messages: messages, channels: ["bot-session"]))
        await store.load()
        let palette = BotChannelPalette.standard(for: .light)
        for width in [CGFloat(300), 393] {
            for handled in [false, true] {
                let row = BotEventRow(group: BotFoldGroup(id: "p1", events: [events[0]]), palette: palette,
                                      layout: .compact, isExpanded: .constant(false),
                                      handling: BotRowHandling(isHandled: handled, onMark: {}, onUndo: {}))
                try write(row, name: "alert-row-\(handled ? "handled" : "unhandled")-\(Int(width))", width: width, to: directory!)
            }
            let banner = BotEarlierAlerts(sessionID: "bot-session", events: [events[0]], palette: palette)
                .environment(\.channelAlerts, store)
            try write(banner, name: "earlier-alerts-\(Int(width))", width: width, to: directory!)
        }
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

    private func height(of view: some View, width: CGFloat) throws -> CGFloat {
        let renderer = ImageRenderer(content: view.frame(width: width))
        renderer.scale = 1
        return CGFloat(try XCTUnwrap(renderer.cgImage).height)
    }

    private func width(of view: some View, proposed: CGFloat?) throws -> CGFloat {
        let renderer = ImageRenderer(content: view.fixedSize(horizontal: proposed == nil, vertical: true))
        renderer.proposedSize = ProposedViewSize(width: proposed, height: nil)
        renderer.scale = 1
        return CGFloat(try XCTUnwrap(renderer.cgImage).width)
    }
}
