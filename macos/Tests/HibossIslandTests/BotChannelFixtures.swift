// Synthetic bot-channel messages and fill charts for the Mac bot-channel tests and renders,
// mirroring the design mockups: two "started" events on two networks, a gas warning repeated
// three times, three fills; plus a plain alerting bot with no fills. Synthetic values only.
// Dependencies: Foundation, HibossKit.

import Foundation
import HibossKit

enum BotChannelFixtures {
    static let sessionID = "bot-session"
    static let executor = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    static let filler = "0xF111" + String(repeating: "0", count: 32) + "EEF2"
    static let now = ISO8601DateFormatter().date(from: "2026-11-30T15:00:00Z")!

    static func message(_ id: String, at time: String, cards: [[String: Any]], text: String? = nil,
                        channel: BotChannelClass? = nil, priority: String = "normal",
                        agent: String = "px-filler") -> HistoryMessage {
        var blocks = cards.map { card -> String in
            let data = (try? JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])) ?? Data()
            return "```hiboss-embed\n\(String(decoding: data, as: UTF8.self))\n```"
        }
        if let text { blocks.insert(text, at: 0) }
        return HistoryMessage(
            id: MessageID(rawValue: id), body: (cards.first?["title"] as? String) ?? text ?? "",
            agentName: agent, direction: "agent_to_boss", status: "delivered", priority: priority,
            metadata: MessageMetadata(options: [], source: "webhook", richContent: blocks.joined(separator: "\n\n"),
                                      channelClass: channel),
            createdAt: time, sessionId: sessionID)
    }

    static func card(title: String, color: Int? = nil, description: String? = nil,
                     fields: [(String, String)] = [], footer: String? = nil) -> [String: Any] {
        var card: [String: Any] = ["title": title]
        if let color { card["color"] = color }
        if let description { card["description"] = description }
        if let footer { card["footer"] = footer }
        if !fields.isEmpty { card["fields"] = fields.map { ["name": $0.0, "value": $0.1, "inline": true] } }
        return card
    }

    static func gasWarning(_ id: String, at time: String, network: String, balance: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Executor gas balance low", color: 0xFFA500,
            description: "\(executor) holds \(balance) native · floor 0.01500 — top up \(executor)",
            fields: [("network", network)])], channel: BotChannelClass(kind: .alert, severity: .warning))
    }

    static func started(_ id: String, at time: String, network: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "px-filler started", color: 0x2ECC71,
            fields: [("mode", "live (private send)"), ("network", network), ("executor", executor),
                     ("filler", filler), ("send endpoints", "3"), ("daily loss cap", "$50"), ("version", "0.1.51")],
            footer: "px-filler")], channel: BotChannelClass(kind: .status))
    }

    static func fill(_ id: String, at time: String, network: String, pair: String, provider: String,
                     net: String, tail: String) -> HistoryMessage {
        let tx = "0x7e57" + String(repeating: "0", count: 56) + tail
        return message(id, at: time, cards: [card(
            title: "Order Filled — \(network) | \(pair) | Profit \(net)", color: 0x3498DB,
            fields: [("net", net), ("provider", provider),
                     ("order", "0x" + String(repeating: "0", count: 60) + tail), ("tx", tx)])],
            channel: BotChannelClass(kind: .fill))
    }

    /// The trading bot from the mockups; `fills: false` drops the three fills (quiet variant).
    static func trading(fills: Bool = true) -> [HistoryMessage] {
        var messages = [
            started("s-arb", at: "2026-11-30T13:29:00Z", network: "Arbitrum (42161)"),
            started("s-bsc", at: "2026-11-30T13:30:00Z", network: "BSC (56)"),
            gasWarning("w-bsc", at: "2026-11-30T13:31:00Z", network: "BSC (56)", balance: "0.01402"),
            gasWarning("w1", at: "2026-11-30T13:50:00Z", network: "Arbitrum (42161)", balance: "0.01402"),
            gasWarning("w2", at: "2026-11-30T14:05:00Z", network: "Arbitrum (42161)", balance: "0.01250"),
            gasWarning("w3", at: "2026-11-30T14:20:00Z", network: "Arbitrum (42161)", balance: "0.01161"),
        ]
        if fills {
            messages += [
                fill("f1", at: "2026-11-30T12:40:00Z", network: "BSC", pair: "USDT/ANTB", provider: "alpha",
                     net: "$0.0277", tail: "0cc3"),
                fill("f2", at: "2026-11-30T12:55:00Z", network: "Arbitrum", pair: "USDC/WETH", provider: "beta",
                     net: "$0.0888", tail: "0bb2"),
                fill("f3", at: "2026-11-30T13:10:00Z", network: "BSC", pair: "USDT/ANTB", provider: "alpha",
                     net: "$0.0619", tail: "0aa1"),
            ]
        }
        return messages
    }

    /// A plain alerting bot (uptime checks): text and coloured embeds, never a fill.
    static func alertsOnly() -> [HistoryMessage] {
        let agent = "uptime-watch"
        return [
            message("u1", at: "2026-11-30T09:12:00Z", cards: [card(
                title: "Deploy finished", color: 0x3B82F6, fields: [("service", "api"), ("version", "2.4.0")])],
                channel: BotChannelClass(kind: .status), agent: agent),
            message("u2", at: "2026-11-30T11:02:00Z", cards: [card(
                title: "Database unreachable", color: 0xE53935, description: "db-primary refused 5 of 5 probes",
                fields: [("service", "db-primary"), ("region", "eu-west")])],
                channel: BotChannelClass(kind: .alert, severity: .critical), agent: agent),
            message("u3", at: "2026-11-30T11:09:00Z", cards: [card(
                title: "Database recovered", color: 0x2ECC71, fields: [("service", "db-primary"), ("downtime", "7 min")])],
                channel: BotChannelClass(kind: .status), agent: agent),
            message("u4", at: "2026-11-30T14:41:00Z", cards: [],
                    text: "API latency above 2 s on /v1/sessions for 5 minutes", priority: "high", agent: agent),
        ]
    }

    /// 24 synthetic hours ending 2026-11-30T14. `fills: false` is a channel quiet for three days.
    static func chart(fills: Bool) -> FillChart {
        let counts = [0, 0, 1, 0, 0, 0, 2, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 3, 0, 1, 0, 0, 2, 0]
        let buckets = counts.enumerated().map { index, count in
            let hour = (15 + index) % 24
            let day = index < 9 ? 29 : 30
            return FillChart.Bucket(hour: String(format: "2026-11-%02dT%02d", day, hour), // i18n-exempt: data key
                fills: fills ? count : 0, priced: fills ? max(0, count - (index == 17 ? 1 : 0)) : 0,
                netUnits: fills ? Int64(count) * 383 : 0)
        }
        let providers = fills ? [FillChart.Provider(provider: "alpha", priced: 7, fills: 7, netUnits: 2_611),
                                 FillChart.Provider(provider: "beta", priced: 3, fills: 4, netUnits: 1_599)] : []
        let last = ISO8601DateFormatter().date(from: fills ? "2026-11-30T13:00:00Z" : "2026-11-27T09:00:00Z")
        return FillChart(buckets: buckets, providers: providers, lastFillAt: last)
    }

    /// What the server answers for a channel that has never had a fill.
    static let neverFilled = FillChart(
        buckets: (0..<24).map { FillChart.Bucket(hour: "2026-11-30T\($0)", fills: 0, priced: 0, netUnits: 0) },
        providers: [], lastFillAt: nil)
}
