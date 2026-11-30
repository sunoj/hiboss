// Splits a webhook message's rich content into cards and loose text, and reads explorer links.
// Exports internal BotEventContent for BotEvent; no view code.
// Dependencies: MessageMarkdown block parsing, MessageEmbed decoding, BotAddress detection.

import Foundation

struct BotEventContent {
    /// Decoded cards that are real embeds (not text-only blocks).
    let cards: [MessageEmbed]
    /// The message text outside the cards, nil when there is none.
    let text: String?

    init(_ source: String) {
        var cards: [MessageEmbed] = []
        var text: [String] = []
        for block in MessageMarkdown.blocks(source) {
            guard case .embed = block.kind else {
                text.append(block.text)
                continue
            }
            guard let embed = MessageEmbed.decode(block.text) else { continue }
            if !embed.isTextOnly {
                cards.append(embed)
            } else if let value = embed.text {
                text.append(value)
            }
        }
        self.cards = cards
        let joined = text.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = joined.isEmpty ? nil : joined
    }

    /// For a message without a card title: its first text line is the title, the rest the description.
    func titleAndRest(body: String) -> (title: String, rest: String?) {
        let source = text ?? body.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = source.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
        let title = lines.first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let rest = lines.count > 1 ? String(lines[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (title.isEmpty ? body : title, rest.isEmpty ? nil : rest)
    }

    /// Address id -> link, for Markdown links whose text or URL holds an address and for bare
    /// explorer URLs (`https://…/address/0x…`). The first link for an address wins.
    static func explorerLinks(in texts: [String]) -> [String: URL] {
        var links: [String: URL] = [:]
        for text in texts {
            for match in text.matches(of: /\[([^\]]*)\]\((https?:\/\/[^\s)]+)\)/) {
                guard let url = URL(string: String(match.output.2)) else { continue }
                let found = BotAddress.find(in: String(match.output.1)) + BotAddress.find(in: url.absoluteString)
                for address in found where links[address.id] == nil { links[address.id] = url }
            }
            for match in text.matches(of: /https?:\/\/[^\s)\]>]+/) {
                guard let url = URL(string: String(match.output)) else { continue }
                for address in BotAddress.find(in: url.path) where links[address.id] == nil {
                    links[address.id] = url
                }
            }
        }
        return links
    }
}
