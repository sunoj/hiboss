// Built-in network -> block explorer table, used when a bot sends a bare address without a link.
// Exports BotExplorer: match a network by chain id ("BSC (56)") or by name, build address/tx URLs.
// Dependencies: Foundation only. Links the bot itself sends always win over this table.

import Foundation

public struct BotExplorer: Equatable, Sendable {
    public let name: String
    public let chainID: Int
    public let host: String
    let aliases: [String]

    public static let known: [BotExplorer] = [
        BotExplorer(name: "Ethereum", chainID: 1, host: "etherscan.io",
                    aliases: ["ethereum", "eth", "ethereum mainnet", "eth mainnet"]),
        BotExplorer(name: "BSC", chainID: 56, host: "bscscan.com",
                    aliases: ["bsc", "bnb", "bnb chain", "bnb smart chain", "binance smart chain"]),
        BotExplorer(name: "Polygon", chainID: 137, host: "polygonscan.com",
                    aliases: ["polygon", "polygon pos", "matic"]),
        BotExplorer(name: "Arbitrum", chainID: 42161, host: "arbiscan.io",
                    aliases: ["arbitrum", "arbitrum one", "arb"]),
        BotExplorer(name: "Optimism", chainID: 10, host: "optimistic.etherscan.io",
                    aliases: ["optimism", "op mainnet"]),
        BotExplorer(name: "Base", chainID: 8453, host: "basescan.org", aliases: ["base"]),
    ]

    /// The network a value names, in this order: a known chain id in parentheses ("BSC (56)"),
    /// a known name compared case-insensitively as whole words ("Arbitrum One"), then a known
    /// chain id standing alone ("chain 42161"). Unknown networks give nil, never a guess.
    public static func match(_ value: String) -> BotExplorer? {
        let bracketed = value.matches(of: /\((\d+)\)/).compactMap { Int($0.output.1) }
        if let byID = known.first(where: { bracketed.contains($0.chainID) }) { return byID }
        let words = value.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard !words.isEmpty else { return nil }
        let padded = " \(words) "
        if let byName = known.first(where: { $0.aliases.contains { padded.contains(" \($0) ") } }) {
            return byName
        }
        let numbers = value.matches(of: /\d+/).compactMap { Int($0.output) }
        return known.first { numbers.contains($0.chainID) }
    }

    /// `https://<host>/address/<a>` or `https://<host>/tx/<hash>`.
    public func url(for address: BotAddress) -> URL? {
        let path = address.kind == .transaction ? "tx" : "address"
        return URL(string: "https://\(host)/\(path)/\(address.value)")
    }
}
