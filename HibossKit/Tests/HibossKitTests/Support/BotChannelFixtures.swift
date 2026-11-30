// Synthetic bot-channel messages for the BotChannel tests and renders. Addresses are made up
// (0x5EED…, 0xF111…, 0x7E57…); nothing here comes from a real channel.
// Dependencies: Foundation and HibossKit.

import Foundation
@testable import HibossKit

enum BotFixtures {
    static let executor = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    static let filler = "0xF111" + String(repeating: "0", count: 32) + "EEF2"
    static func tx(_ tail: String) -> String { "0x7e57" + String(repeating: "0", count: 56) + tail }
    static let amber = 0xFFA500
    static let red = 0xE53935
    static let green = 0x2ECC71

    struct Field {
        let name: String
        let value: String
        var inline = true
    }

    /// A webhook message whose rich content holds one card per entry in `cards`.
    static func message(_ id: String, at time: String, cards: [[String: Any]], text: String? = nil,
                        channel: BotChannelClass? = nil, priority: String = "normal") -> HistoryMessage {
        var blocks = cards.map { card -> String in
            let data = try! JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])
            return "```hiboss-embed\n\(String(decoding: data, as: UTF8.self))\n```"
        }
        if let text { blocks.insert(text, at: 0) }
        return HistoryMessage(
            id: MessageID(rawValue: id), body: (cards.first?["title"] as? String) ?? text ?? "",
            agentName: "px-filler", direction: "agent_to_boss", status: "delivered", priority: priority,
            metadata: MessageMetadata(options: [], source: "webhook", richContent: blocks.joined(separator: "\n\n"),
                                      channelClass: channel),
            createdAt: time, sessionId: "bot-session")
    }

    static func card(title: String, color: Int? = nil, description: String? = nil,
                     fields: [Field] = [], url: String? = nil, footer: String? = nil) -> [String: Any] {
        var card: [String: Any] = ["title": title]
        if let color { card["color"] = color }
        if let description { card["description"] = description }
        if let url { card["url"] = url }
        if let footer { card["footer"] = footer }
        if !fields.isEmpty {
            card["fields"] = fields.map { ["name": $0.name, "value": $0.value, "inline": $0.inline] }
        }
        return card
    }

    /// "Executor gas balance low" for one network.
    static func gasWarning(_ id: String, at time: String, network: String, balance: String = "0.01161") -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Executor gas balance low", color: amber,
            description: "\(executor) holds \(balance) native · floor 0.01500 — top up \(executor)",
            fields: [Field(name: "network", value: network)])],
            channel: BotChannelClass(kind: .alert, severity: .warning))
    }

    static func started(_ id: String, at time: String, network: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "px-filler started", color: green,
            fields: [Field(name: "mode", value: "live (private send)"), Field(name: "network", value: network),
                     Field(name: "executor", value: executor), Field(name: "filler", value: filler),
                     Field(name: "send endpoints", value: "3"), Field(name: "daily loss cap", value: "$50"),
                     Field(name: "version", value: "0.1.51")],
            footer: "px-filler")],
            channel: BotChannelClass(kind: .status))
    }

    static func fillCard(network: String, pair: String, provider: String, net: String, tail: String) -> [String: Any] {
        card(title: "Order Filled — \(network) | \(pair) | Profit \(net)", color: 0x3498DB, fields: [
            Field(name: "net", value: net), Field(name: "provider", value: provider),
            Field(name: "order", value: "0x" + String(repeating: "0", count: 60) + tail),
            Field(name: "tx", value: tx(tail)),
        ])
    }

    static func fill(_ id: String, at time: String, network: String = "BSC", pair: String = "USDT/ANTB",
                     provider: String = "alpha", net: String = "$0.0619", tail: String = "0aa1") -> HistoryMessage {
        message(id, at: time, cards: [fillCard(network: network, pair: pair, provider: provider, net: net, tail: tail)],
                channel: BotChannelClass(kind: .fill))
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func events(_ messages: [HistoryMessage]) -> [BotEvent] {
        BotEventGrouping.sorted(messages.map(BotEvent.init(message:)))
    }
}
