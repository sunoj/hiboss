// Renders Markdown documents with selectable native text and horizontally scrollable tables.
// Exports: MarkdownDocumentView; wide tables do not widen the reading window.
// Dependencies: SwiftUI, HibossKit MessageMarkdownView, MarkdownTableView and MarkdownDocumentSections.

import SwiftUI

public struct MarkdownDocumentView: View {
    private let source: String

    public init(source: String) { self.source = source }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(MarkdownDocumentSections.parse(source).enumerated()), id: \.offset) { _, section in
                switch section {
                case .text(let text):
                    MessageMarkdownView(text)
                case .table(let table):
                    MarkdownTableView(table: table)
                        .accessibilityIdentifier("message.attachment.markdown.table")
                }
            }
        }
        .font(.body)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}
