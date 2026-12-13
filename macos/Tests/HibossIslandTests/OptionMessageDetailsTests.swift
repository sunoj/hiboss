// Verifies the island's collapsible message details: the length policy and rendered heights.
// Exports: OptionMessageDetailsTests (logic and ImageRenderer only; opens no windows).
// Dependencies: SwiftUI ImageRenderer, XCTest, and the production details views.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class OptionMessageDetailsTests: XCTestCase {
    private let longDetails = """
        aid 11.17.0 is installed on this Mac and on air.
        Proposed `[project] stage` mapping for five repositories:
        - hiboss: release
        - ai-dispatch: build
        - smart-router: build
        - aich: explore
        Nothing is pushed; each config is committed locally.
        """

    func testExpandedParagraphsShareOneTextLayout() throws {
        let source = "First **paragraph**.\n\nSecond `paragraph`.\n\nFinal paragraph."
        let actual = OptionMessageDetails(text: source, isExpanded: .constant(true), previewLineCount: 12)
        let expected = Text(MessageMarkdown.inline(source))
            .font(.callout)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        XCTAssertEqual(try renderedHeight(actual), try renderedHeight(expected))
    }

    func testSelectionPreservesParagraphsAndInlineFormatting() throws {
        let source = "First **paragraph**.\n\nSecond `paragraph`.\n\nFinal paragraph."
        let prose = try XCTUnwrap(OptionDetailsPolicy.continuousProse(source))
        XCTAssertEqual(String(prose.characters), "First paragraph.\n\nSecond paragraph.\n\nFinal paragraph.")
        XCTAssertTrue(prose.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true })
        XCTAssertTrue(prose.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
    }

    func testStructuredContentKeepsItsControlsAndCopiesTheEntireSource() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for body in ["```copy\nhello\n```", "| A | B |\n|---|---|\n| 1 | 2 |", "- one\n- two"] {
            let source = "Introduction\n\n" + body + "\n\nConclusion"
            XCTAssertNil(OptionDetailsPolicy.continuousProse(source))
            let details = OptionMessageDetails(text: source, isExpanded: .constant(true))
            XCTAssertTrue(details.copyDetails(to: board))
            XCTAssertEqual(board.string(forType: .string), source)
        }
    }

    func testExpandedProseAppearance() throws {
        let source = """
        The worker stopped during setup. Its local state was still in use.

        The current workaround keeps the original files and retries when the worker is idle.

        The proposed change adds a check before setup and keeps the existing recovery path.
        """
        for scheme in [ColorScheme.light, .dark] {
            let content = OptionMessageDetails(text: source, isExpanded: .constant(true),
                textColor: .primary, toggleColor: .secondary)
                .frame(width: 384).padding(18)
                .background(scheme == .light ? Color.white : Color.black)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertGreaterThan(image.height, 200)
            if let folder = ProcessInfo.processInfo.environment["HIBOSS_SETTINGS_SHOTS"] {
                let url = URL(fileURLWithPath: folder, isDirectory: true)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png,
                    properties: [:]))
                try png.write(to: url.appendingPathComponent("details-\(scheme == .light ? "light" : "dark").png"))
            }
        }
    }

    func testShortDetailsNeedNoToggle() {
        XCTAssertFalse(OptionDetailsPolicy.isLong("Commit stage to 5 repos locally; no push"))
        XCTAssertFalse(OptionDetailsPolicy.isLong("one\ntwo\nthree"))
        XCTAssertFalse(OptionDetailsPolicy.isLong(String(repeating: "界", count: 84)))
    }

    func testManyLinesOrWideTextCollapse() {
        XCTAssertTrue(OptionDetailsPolicy.isLong("one\ntwo\nthree\nfour"))
        XCTAssertTrue(OptionDetailsPolicy.isLong(String(repeating: "word ", count: 40)))
        XCTAssertTrue(OptionDetailsPolicy.isLong(String(repeating: "界", count: 85)))
        XCTAssertTrue(OptionDetailsPolicy.isLong(longDetails))
    }

    func testCollapsedPreviewIsShorterThanExpandedDetails() throws {
        let collapsed = try renderedHeight(OptionMessageDetails(text: longDetails, isExpanded: .constant(false)))
        let expanded = try renderedHeight(OptionMessageDetails(text: longDetails, isExpanded: .constant(true)))
        XCTAssertLessThan(collapsed, expanded)
        // Three callout lines plus the toggle, never the whole message.
        XCTAssertLessThan(collapsed, 100, "collapsed preview grew to \(collapsed)")
    }

    func testQuestionBodyGrowsWithDetails() throws {
        let plain = try renderedHeight(OptionMessageBody(text: "Apply the mapping?", attachment: nil))
        let detailed = try renderedHeight(OptionMessageBody(text: "Apply the mapping?",
            details: "Commit stage to 5 repos locally; no push", attachment: nil))
        XCTAssertGreaterThan(detailed, plain + 10)
    }

    private func renderedHeight(_ view: some View) throws -> CGFloat {
        let renderer = ImageRenderer(content: view.frame(width: 384)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.black).environment(\.colorScheme, .dark))
        renderer.scale = 1
        return try XCTUnwrap(renderer.cgImage).height.cgFloat
    }
}

private extension Int {
    var cgFloat: CGFloat { CGFloat(self) }
}
