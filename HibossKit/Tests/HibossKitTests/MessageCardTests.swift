// Message cards: the Swift scanner and MessageMarkdown agree with the shared fence case table,
// untrusted bodies decode only as display cards, placeholders replace cards in plain text, and a
// message with prose and a card renders in light and dark (PNGs when HIBOSS_PANEL_SHOTS is set).
// Dependencies: XCTest, SwiftUI ImageRenderer, ImageIO and panel-runtime/fixtures/message-cards.

import ImageIO
import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class MessageCardTests: XCTestCase {
    nonisolated static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../panel-runtime/fixtures/message-cards").standardized

    private struct FenceCase: Decodable {
        struct Card: Decodable, Equatable { let body: String; let closed: Bool }
        let name: String
        let source: String
        let cards: [Card]
    }

    private struct FenceTable: Decodable { let cases: [FenceCase] }

    private func reportBody() throws -> String {
        try String(contentsOf: Self.fixtures.appendingPathComponent("report.json"), encoding: .utf8)
    }

    private func fence(_ body: String) -> String { "```hiboss-card\n\(body)\n```" }

    func testScannerAndMarkdownMatchTheSharedFenceTable() throws {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("fences.json"))
        let table = try JSONDecoder().decode(FenceTable.self, from: data)
        XCTAssertGreaterThan(table.cases.count, 15)
        for testCase in table.cases {
            let found = MessageCardFences.scan(testCase.source).map {
                FenceCase.Card(body: $0.body, closed: $0.endLine != nil)
            }
            XCTAssertEqual(found, testCase.cards, testCase.name)
            let blocks = MessageMarkdown.blocks(testCase.source).filter { $0.kind == .card }.map(\.text)
            XCTAssertEqual(blocks, testCase.cards.filter(\.closed).map(\.body), "markdown: \(testCase.name)")
        }
    }

    func testReportCardDecodesWithItsState() throws {
        let card = try XCTUnwrap(MessageCard(body: try reportBody()))
        XCTAssertEqual(card.catalogVersion, 3)
        XCTAssertEqual(card.spec.root, "main")
        XCTAssertEqual(card.state.object?["outcomes"]?.object?["passed"], .number(395))
        XCTAssertEqual(MessageCard.label(try reportBody()), "Overnight sweep")
    }

    func testUntrustedBodiesThatAreNotDisplayCardsDecodeToNil() throws {
        let metric = #"{"type":"Metric","props":{"label":"p95","value":1},"children":[]}"#
        XCTAssertNotNil(MessageCard(body: #"{"catalogVersion":1,"spec":{"root":"m","elements":{"m":\#(metric)}}}"#))
        let toggle = #"{"type":"Toggle","props":{"label":"x","value":{"$bindState":"/x"}},"children":[]}"#
        XCTAssertNil(MessageCard(body: #"{"catalogVersion":1,"spec":{"root":"t","elements":{"t":\#(toggle)}}}"#))
        let action = #"{"type":"Metric","props":{"label":"p95","value":1},"children":[],"on":{"press":{"action":"submitRequest"}}}"#
        XCTAssertNil(MessageCard(body: #"{"catalogVersion":1,"spec":{"root":"m","elements":{"m":\#(action)}}}"#))
        XCTAssertNil(MessageCard(body: #"{"catalogVersion":4,"spec":{"root":"m","elements":{"m":\#(metric)}}}"#))
        XCTAssertNil(MessageCard(body: #"{"catalogVersion":1,"spec":{"root":"x","elements":{"m":\#(metric)}}}"#))
        XCTAssertNil(MessageCard(body: "{nope"))
    }

    func testPlainTextReplacesClosedCardsWithLabelledPlaceholders() throws {
        let source = "Lead\n\(fence(try reportBody()))\nTail\n\(fence("{bad"))\n```hiboss-card\n{}"
        let card = kitL("Card")
        XCTAssertEqual(MessageCardFences.plainText(source),
                       "Lead\n[\(card): Overnight sweep]\nTail\n[\(card)]\n```hiboss-card\n{}")
        XCTAssertEqual(MessageCardFences.plainText("plain\ntext"), "plain\ntext")
    }

    func testMessageWithProseAndCardRendersInBothAppearances() throws {
        let content = "The overnight sweep finished.\n\n\(fence(try reportBody()))\n\nOnly the cold cache moved."
        for scheme in [ColorScheme.light, .dark] {
            let view = MessageMarkdownView(content)
                .padding(16).frame(width: 390).background(scheme == .dark ? Color.black : Color.white)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertGreaterThan(image.height, 600, "the card adds its chart, table and distribution")
            try write(image, name: "message-card-\(scheme == .dark ? "dark" : "light")")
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
