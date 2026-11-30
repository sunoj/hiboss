// The stability contract: every shape renders at the same height with empty, partial and
// overflowing data, with or without an open question or an acknowledgement, in both densities;
// the strip band is one height for 1, 2 or 5 cards. Rendered with ImageRenderer (no windows).
// Exports: SessionCardHeightTests. Dependencies: XCTest, SwiftUI, HibossKit, SessionCardFixtures.

import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class SessionCardHeightTests: XCTestCase {
    private typealias Fx = SessionCardFixtures
    private let palette = SessionCardPalette.standard(for: .light)

    private func renderedHeight(_ view: some View, width: CGFloat) throws -> CGFloat {
        let renderer = ImageRenderer(content: view.frame(width: width))
        renderer.scale = 1
        return CGFloat(try XCTUnwrap(renderer.cgImage).height)
    }

    func testEveryShapeKeepsOneHeightWhateverItsData() throws {
        var fixtures = try Fx.catalogNames.map { name in (name, try Fx.catalog(name), try Fx.states(for: name)) }
        let form = try PanelFixtures.load().mixed
        fixtures.append(("mixed", form, [("empty", .object([:])), ("partial", form.initialState)]))
        for (name, fixture, states) in fixtures {
            for density in SessionCardDensity.allCases {
                let expected = SessionCardMetrics.height(for: fixture.cardShape, density: density)
                for (variant, state) in states {
                    let variants: [(String, SessionCardContent)] = [
                        ("plain", Fx.content(fixture, state: state)),
                        ("needs", Fx.content(fixture, state: state, needs: Fx.needs)),
                        ("ack", Fx.content(fixture, state: state, stateValue: .lost, acknowledge: true)),
                    ]
                    for (attention, content) in variants {
                        let face = SessionCardFace(content: content, density: density, palette: palette) { _ in }
                        XCTAssertEqual(try renderedHeight(face, width: density == .column ? 360 : 300), expected,
                                       "\(name) \(density) \(variant) \(attention)")
                    }
                }
            }
        }
    }

    func testDesignHeights() {
        XCTAssertEqual(PanelCardShape.allCases.map { SessionCardMetrics.columnHeight(for: $0) },
                       [268, 212, 148, 148, 172, 120])
        #if os(macOS)
        XCTAssertEqual(SessionCardMetrics.stripHeight, 132)
        #endif
    }

    func testTheStripBandIsOneHeightForAnyCount() throws {
        var heights: Set<CGFloat> = []
        for count in [1, 2, 5] {
            let live = (0..<count).map { SessionCardSlot(id: "c\($0)", state: .running, pendingCount: $0 == 4 ? 1 : 0,
                                                         needsAcknowledgement: false) }
            let strip = SessionCardStripContainer(cards: SessionCardSet(live: live), palette: palette,
                                                  onEarlier: {}, onSummary: {}) { _ in Color.gray }
            heights.insert(try renderedHeight(strip, width: 640))
        }
        XCTAssertEqual(heights, [SessionCardStripContainer<Color>.bandHeight()])
        let onlyEarlier = SessionCardSet(earlier: [SessionEarlierCard(id: "e", state: .completed, endedAt: nil,
                                                                      hasUnreadResult: false)])
        let header = SessionCardStripContainer(cards: onlyEarlier, palette: palette, onEarlier: {}, onSummary: {}) { _ in
            Color.gray
        }
        XCTAssertEqual(try renderedHeight(header, width: 640), SessionCardMetrics.stripHeaderHeight)
    }

    func testASessionWithNoCardsShowsNothing() throws {
        let strip = SessionCardStripContainer(cards: .empty, palette: palette, onEarlier: {}, onSummary: {}) { _ in
            Color.gray
        }
        let column = SessionCardsColumnContainer(cards: .empty, palette: palette, onEarlier: {}, onMore: {}) { _ in
            Color.gray
        }
        let renderer = ImageRenderer(content: VStack(spacing: 0) { strip; column }.frame(width: 320))
        XCTAssertNil(renderer.cgImage, "no band, no section, no empty space")
    }

    func testTheColumnShowsThreeCardsThenOneFixedRow() throws {
        func column(_ count: Int) throws -> CGFloat {
            let live = (0..<count).map { SessionCardSlot(id: "c\($0)", state: .running, pendingCount: 0,
                                                         needsAcknowledgement: false) }
            return try renderedHeight(SessionCardsColumnContainer(cards: SessionCardSet(live: live), palette: palette,
                onEarlier: {}, onMore: {}) { _ in Color.gray.frame(height: 100) }, width: 360)
        }
        let four = try column(4)
        XCTAssertEqual(try column(9), four, "cards beyond the third never push the column")
        XCTAssertEqual(four - (try column(3)), SessionCardMetrics.moreRowHeight + 10)
    }
}
