// Renders selectable Markdown using native text, semantic fonts, and Dynamic Type.
// Exports MessageMarkdownView for iOS and macOS message details and transcripts.
// Dependencies: SwiftUI, the MessageMarkdown block parser, MarkdownDocumentSections, MarkdownTableView
// and MessageCardView.

import SwiftUI

public struct MessageMarkdownView: View {
    /// A message is prose blocks and pipe tables, in source order; fenced code is never a table.
    enum Piece { case block(MessageMarkdownBlock), table(MarkdownDocumentTable) }

    private let pieces: [Piece]
    private let cards: Bool

    /// `cards: false` is for text that sits inside a card, so it can never draw another card.
    public init(_ source: String, cards: Bool = true) {
        pieces = Self.pieces(source)
        self.cards = cards
    }

    static func pieces(_ source: String) -> [Piece] {
        guard source.contains("|") else { return MessageMarkdown.blocks(source).map(Piece.block) }
        return MarkdownDocumentSections.parse(source).flatMap { section -> [Piece] in
            switch section {
            case .text(let text): MessageMarkdown.blocks(text).map(Piece.block)
            case .table(let table): [.table(table)]
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .block(let block): blockView(block)
                case .table(let table):
                    MarkdownTableView(table: table).accessibilityIdentifier("message.markdown.table")
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func blockView(_ block: MessageMarkdownBlock) -> some View {
        switch block.kind {
        case .paragraph:
            inline(block.text)
        case .heading(let level):
            inline(block.text).font(level == 1 ? .title2.bold() : .headline)
                .accessibilityAddTraits(.isHeader)
        case .item(let marker):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: marker).accessibilityHidden(true)
                inline(block.text)
            }
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(.secondary).frame(width: 3)
                inline(block.text).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        case .code:
            code(block.text)
        case .copy(let label):
            CopyableTextBlock(label: label, text: block.text)
        case .embed:
            if cards, let embed = MessageEmbed.decode(block.text) { MessageEmbedCard(embed) }
            else { code(block.text) }
        case .card:
            if !cards {
                Text(verbatim: MessageCardFences.placeholder(MessageCard.label(block.text))).foregroundStyle(.secondary)
            } else if let card = MessageCard(body: block.text) {
                // The store belongs to this body: a reused row showing another card starts fresh.
                MessageCardView(card).id(block.text)
            }
            else { MessageCardNotice(label: MessageCard.label(block.text)) }
        }
    }

    private func code(_ text: String) -> some View {
        Text(verbatim: text).font(.callout.monospaced())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func inline(_ text: String) -> some View {
        Text(MessageMarkdown.inline(text)).fixedSize(horizontal: false, vertical: true)
    }
}
