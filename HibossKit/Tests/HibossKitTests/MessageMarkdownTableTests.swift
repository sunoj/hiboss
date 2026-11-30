// Verifies that message Markdown draws pipe tables as tables, keeps surrounding prose, and never
// reads a table inside fenced code.
// Exports MessageMarkdownTableTests. Dependencies: XCTest and HibossKit MessageMarkdownView.

import XCTest
@testable import HibossKit

final class MessageMarkdownTableTests: XCTestCase {
    private func shape(_ source: String) -> [String] {
        MessageMarkdownView.pieces(source).map {
            switch $0 {
            case .block(let block): if case .code = block.kind { "code" } else { "text" }
            case .table(let table): "table:\(table.header.count)x\(table.rows.count)"
            }
        }
    }

    func testATableBetweenParagraphsRendersAsATable() {
        let source = """
        The release evidence is one remote task per check.

        | Option | Release time | Cost |
        |---|---|---|
        | **A. Batch on colab-gpu** | about 30–45 min | about 1.3 units |
        | **B. Keep the Mac** | about 35 min | 0 |

        One task per journey would take about 60 min.
        """
        XCTAssertEqual(shape(source), ["text", "table:3x2", "text"])
    }

    func testPipesInsideFencedCodeStayCode() {
        let source = "```\n| a | b |\n|---|---|\n| 1 | 2 |\n```"
        XCTAssertEqual(shape(source), ["code"])
    }

    func testTextWithoutATableIsUnchanged() {
        XCTAssertEqual(shape("Just a line with a | pipe."), ["text"])
    }
}
