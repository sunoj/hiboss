// One order fill read from a fill card ("Order Filled — BSC | USDT/ANTB | Profit $0.0619").
// Exports BotFill: network, pair, provider, signed net in ten-thousandths of a dollar, tx and order.
// Dependencies: MessageEmbed, MessageMarkdown, BotAddress, BotExplorer; mirrors server channel-charts/fills.ts.

import Foundation

public struct BotFill: Identifiable, Equatable, Sendable {
    /// `<message id>#<card index>`: stable, because it depends only on the message.
    public let id: String
    public let network: String?
    public let pair: String?
    public let provider: String?
    /// The net as the bot wrote it ("$0.0619", "-$0.0100", "n/a").
    public let net: String?
    /// The net in ten-thousandths of a dollar when it reads as a dollar amount.
    public let netUnits: Int64?
    public let tx: BotAddress?
    public let order: BotAddress?
    public let time: Date
    public let explorer: BotExplorer?
    let txLink: URL?

    public var txURL: URL? { txLink ?? tx.flatMap { explorer?.url(for: $0) } }

    init(card: MessageEmbed, index: Int, messageID: MessageID, time: Date, links: [String: URL]) {
        id = "\(messageID.rawValue)#\(index)"
        var named: [String: String] = [:]
        for field in card.fields {
            let name = field.name.trimmingCharacters(in: .whitespaces).lowercased()
            if named[name] == nil { named[name] = field.value.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let heading = card.title.flatMap { $0.wholeMatch(of: /Order Filled — (.{1,40}?) \| (.+) \| Profit (.+)/) }
        network = heading.map { String($0.output.1).trimmingCharacters(in: .whitespaces) }
            ?? named["network"] ?? named["chain"]
        pair = heading.map { String($0.output.2).trimmingCharacters(in: .whitespaces) } ?? named["pair"] ?? card.title
        provider = named["provider"].map(Self.plain)
        let net = named["net"] ?? heading.map { String($0.output.3).trimmingCharacters(in: .whitespaces) }
        self.net = net.map(Self.plain)
        netUnits = self.net.flatMap(Self.units)
        tx = named["tx"].flatMap { BotAddress.find(in: $0).first }
        order = named["order"].flatMap { BotAddress.find(in: $0).first }
        self.time = card.timestamp ?? time
        explorer = network.flatMap(BotExplorer.match)
        txLink = tx.flatMap { links[$0.id] }
    }

    private static func plain(_ value: String) -> String {
        String(MessageMarkdown.inline(value).characters).trimmingCharacters(in: .whitespaces)
    }

    /// `$1.25` -> 12500, `-$0.0100` -> -100; anything else (more than 4 decimals, "n/a") -> nil.
    static func units(_ value: String) -> Int64? {
        guard let parts = value.wholeMatch(of: /(-?)\$(\d{1,9})(?:\.(\d{1,4}))?/),
              let whole = Int64(parts.output.2) else { return nil }
        let fraction = Int64(String((parts.output.3 ?? "").padding(toLength: 4, withPad: "0", startingAt: 0))) ?? 0
        let absolute = whole * 10_000 + fraction
        return parts.output.1.isEmpty ? absolute : -absolute
    }
}
