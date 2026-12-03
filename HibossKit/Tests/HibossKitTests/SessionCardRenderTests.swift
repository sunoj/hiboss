// Opt-in render evidence for session cards: set HIBOSS_RENDER_DIR to write PNGs of every shape in
// both densities, the attention and lifecycle states, the column section, the strip band and the
// Earlier list, in light and dark. Without the variable the test is skipped. Synthetic data only.
// Dependencies: XCTest, SwiftUI ImageRenderer, ImageIO, HibossKit and SessionCardFixtures.

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import HibossKit

@MainActor
final class SessionCardRenderTests: XCTestCase {
    private typealias Fx = SessionCardFixtures

    private var directory: URL? {
        ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func testRendersEveryShapeInBothDensities() throws {
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to write session-card renders")
        for scheme in [ColorScheme.light, .dark] {
            let palette = SessionCardPalette.standard(for: scheme)
            for name in Fx.catalogNames + ["mixed"] {
                let fixture = name == "mixed" ? try PanelFixtures.load().mixed : try Fx.catalog(name)
                let state = Self.showcaseState(name) ?? fixture.initialState
                let stem = String(name.split(separator: ".")[0])
                for density in SessionCardDensity.allCases {
                    let width: CGFloat = density == .column ? 360 : 300
                    let face = SessionCardFace(content: Fx.content(fixture, state: state), density: density,
                                               palette: palette) { _ in }
                    try render(face, name: "card-\(stem)-\(density.rawValue)-\(Self.tag(scheme))", width: width, scheme: scheme)
                }
            }
        }
    }

    func testRendersCompactObservationTimelineAndProgress() throws {
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to write session-card renders")
        let published = try XCTUnwrap(panelDate("2026-12-03T03:20:00Z"))
        let observed = published.addingTimeInterval(17 * 60)
        let palette = SessionCardPalette.standard(for: .light)
        let pill = SessionCardPill(text: "as of " + observed.formatted(date: .omitted, time: .shortened),
                                   tone: .stale)
        let other = OtherDigest(headline: nil, headlineLabel: nil, caption: "Offline cache validation", chart: nil)
        let historical = SessionCardContent(id: "observations", title: "Release verification", digest: .other(other),
            pill: pill, state: .running, fallbackChart: .timeline(published: published, observed: observed))
        let checklist = try Fx.catalog("todo.json")
        let task = Fx.checklist(done: 7, inProgress: 0, blocked: 0, pending: 0)
        let face = VStack(spacing: 10) {
            SessionCardFace(content: historical, density: .strip, palette: palette) { _ in }
            SessionCardFace(content: Fx.content(checklist, state: task), density: .strip, palette: palette) { _ in }
        }
        try render(face, name: "compact-observation-and-checklist", width: 320, scheme: .light)
    }

    func testRendersStatesAndContainers() throws {
        try XCTSkipUnless(directory != nil, "set HIBOSS_RENDER_DIR to write session-card renders")
        let tests = try Fx.catalog("e2e-test-run.json")
        let todo = try Fx.catalog("todo.json")
        let bench = try Fx.catalog("benchmark-sweep.json")
        for scheme in [ColorScheme.light, .dark] {
            let palette = SessionCardPalette.standard(for: scheme)
            let suite = Fx.tests(passed: 18, failed: 1, running: 3, pending: 6)
            let states: [(String, SessionCardContent)] = [
                ("needs-test", Fx.content(tests, state: suite, needs: Fx.needs)),
                ("needs-checklist", Fx.content(todo, state: Self.releaseChecklist, needs: Fx.needs)),
                ("lost", Fx.content(bench, state: bench.initialState,
                                    pill: SessionCardPill(text: "Lost contact · session ended 11:02", tone: .lost),
                                    stateValue: .lost, acknowledge: true)),
                ("done", Fx.content(bench, state: bench.initialState,
                                    pill: SessionCardPill(text: "Completed · 10:20", tone: .done), stateValue: .completed)),
                ("stale", Fx.content(todo, state: Self.releaseChecklist,
                                     pill: SessionCardPill(text: "No update for 4m", tone: .stale))),
            ]
            for (name, content) in states {
                for density in SessionCardDensity.allCases {
                    let face = SessionCardFace(content: content, density: density, palette: palette) { _ in }
                    try render(face, name: "state-\(name)-\(density.rawValue)-\(Self.tag(scheme))",
                               width: density == .column ? 360 : 300, scheme: scheme)
                }
            }
            try renderContainers(palette: palette, scheme: scheme)
        }
    }

    private func renderContainers(palette: SessionCardPalette, scheme: ColorScheme) throws {
        let cards = try SessionCardRenderScenes.contents()
        let set = SessionCardRenderScenes.set(cards)
        let face = { (slot: SessionCardSlot, density: SessionCardDensity) in
            SessionCardFace(content: cards.first { $0.id == slot.id }!, density: density, palette: palette) { _ in }
        }
        let column = SessionCardsColumnContainer(cards: set, palette: palette, onEarlier: {}, onMore: {}) { face($0, .column) }
        try render(column, name: "column-section-\(Self.tag(scheme))", width: 360, scheme: scheme)
        for count in [1, 2] {
            let fits = SessionCardSet(live: Array(set.live.prefix(count)), earlier: set.earlier)
            let page = SessionCardRenderScenes.stripPage(set: fits, palette: palette) { face($0, .strip) }
            try render(page, name: "strip-band-\(count)-\(Self.tag(scheme))", width: 640, scheme: scheme, padding: 0)
        }
        let empty = SessionCardSet(earlier: set.earlier)
        try render(SessionCardsColumnContainer(cards: empty, palette: palette, onEarlier: {}, onMore: {}) { _ in EmptyView() },
                   name: "column-earlier-only-\(Self.tag(scheme))", width: 360, scheme: scheme)
        try render(SessionCardsSummaryRow(cards: set, palette: palette) {}, name: "summary-row-\(Self.tag(scheme))",
                   width: 393, scheme: scheme)
        try render(SessionEarlierCardsList(rows: SessionCardRenderScenes.earlierRows, palette: palette) { _ in }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12)),
                   name: "earlier-list-\(Self.tag(scheme))", width: 340, scheme: scheme)
        try render(SessionCardRenderScenes.window(set: set, palette: palette, column: column) { face($0, .strip) },
                   name: "window-composite-\(Self.tag(scheme))", width: 1100, scheme: scheme, padding: 0)
    }

    static func tag(_ scheme: ColorScheme) -> String { scheme == .dark ? "dark" : "light" }

    /// The release checklist from the design: 21 of 31 done, 2 in progress, 3 blocked, 5 pending.
    static let releaseChecklist = Fx.checklist(done: 21, inProgress: 2, blocked: 3, pending: 5)

    static func showcaseState(_ name: String) -> PanelValue? {
        switch name {
        case "todo.json": releaseChecklist
        case "e2e-test-run.json": Fx.tests(passed: 18, failed: 1, running: 3, pending: 6)
        default: nil
        }
    }

    func render(_ view: some View, name: String, width: CGFloat, scheme: ColorScheme, padding: CGFloat = 16) throws {
        let ground = scheme == .dark ? Color(red: 0.055, green: 0.059, blue: 0.071) : Color(red: 0.949, green: 0.953, blue: 0.961)
        let content = view.frame(width: width).padding(padding).background(ground).environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage, name)
        guard let directory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), name)
    }
}
