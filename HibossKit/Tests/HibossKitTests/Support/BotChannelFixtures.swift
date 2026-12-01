// Synthetic bot-channel messages and charts for the BotChannel tests and renders, from made-up bots:
// deploy-bot ("Deploy finished", total duration in s by service; "Deploy failed", counts only),
// billing-bot ("Invoice paid", total amount in $ by plan; a payout-wallet warning with an address)
// and uptime-watch (alerts and status). Addresses are made up (0x5EED…, 0xF111…, 0x7E57…).
// Dependencies: Foundation and HibossKit.

import Foundation
@testable import HibossKit

enum BotFixtures {
    static let wallet = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    static let vault = "0xF111" + String(repeating: "0", count: 32) + "EEF2"
    static func tx(_ tail: String) -> String { "0x7e57" + String(repeating: "0", count: 56) + tail }
    static let amber = 0xFFA500
    static let red = 0xE53935
    static let green = 0x2ECC71
    static let deploys = "tpl-deploys"
    static let failed = "tpl-failed"
    static let invoices = "tpl-invoices"

    struct Field {
        let name: String
        let value: String
        var inline = true
    }

    /// A webhook message whose rich content holds one card per entry in `cards`.
    static func message(_ id: String, at time: String, cards: [[String: Any]], text: String? = nil,
                        channel: BotChannelClass? = nil, priority: String = "normal",
                        agent: String = "deploy-bot") -> HistoryMessage {
        var blocks = cards.map { card -> String in
            let data = try! JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])
            return "```hiboss-embed\n\(String(decoding: data, as: UTF8.self))\n```"
        }
        if let text { blocks.insert(text, at: 0) }
        return HistoryMessage(
            id: MessageID(rawValue: id), body: (cards.first?["title"] as? String) ?? text ?? "",
            agentName: agent, direction: "agent_to_boss", status: "delivered", priority: priority,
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

    /// uptime-watch: "Disk usage high" for one host.
    static func diskWarning(_ id: String, at time: String, host: String, usage: String = "93%") -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Disk usage high", color: amber,
            description: "Volume /data on \(host) is at \(usage), above the 90% threshold.",
            fields: [Field(name: "host", value: host)])],
            channel: BotChannelClass(kind: .alert, severity: .warning), agent: "uptime-watch")
    }

    /// deploy-bot: "Deploy started" with one short field per line, an address and a version.
    static func deployStarted(_ id: String, at time: String, service: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Deploy started", color: green,
            fields: [Field(name: "mode", value: "blue-green"), Field(name: "service", value: service),
                     Field(name: "signer", value: wallet), Field(name: "replicas", value: "3"),
                     Field(name: "budget", value: "$50"), Field(name: "version", value: "2.4.0")],
            footer: "deploy-bot")],
            channel: BotChannelClass(kind: .status))
    }

    /// billing-bot: the payout wallet is low; the description names its address.
    static func payoutLow(_ id: String, at time: String, network: String, balance: String = "0.0116") -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Payout wallet low", color: amber,
            description: "\(wallet) holds \(balance) ETH · floor 0.0150",
            fields: [Field(name: "network", value: network)])],
            channel: BotChannelClass(kind: .alert, severity: .warning), agent: "billing-bot")
    }

    /// deploy-bot "Deploy finished | api | 42 s", stamped for the Deploys template.
    static func deploy(_ id: String, at time: String, service: String = "api", build: String = "#1287",
                       seconds: Int64 = 42) -> HistoryMessage {
        let duration = "\(seconds) s"
        let stamp = BotRecordStamp(template: deploys, embed: 0,
                                   columns: ["service": service, "build": build, "duration": duration], units: seconds)
        return message(id, at: time, cards: [card(
            title: "Deploy finished | \(service) | \(duration)", color: 0x3498DB,
            fields: [Field(name: "service", value: service), Field(name: "build", value: build),
                     Field(name: "duration", value: duration), Field(name: "region", value: "eu-west")])],
            channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    /// deploy-bot "Deploy failed", stamped for the count-only Failed deploys template.
    static func deployFailed(_ id: String, at time: String, service: String = "web", build: String = "#1281") -> HistoryMessage {
        let stamp = BotRecordStamp(template: failed, embed: 0, columns: ["service": service, "build": build])
        return message(id, at: time, cards: [card(
            title: "Deploy failed", color: 0x3498DB,
            fields: [Field(name: "service", value: service), Field(name: "build", value: build)])],
            channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    /// billing-bot "Invoice paid", stamped for the Invoices template (amount in cents).
    static func invoice(_ id: String, at time: String, customer: String = "Acme Studio", plan: String = "Pro",
                        cents: Int64 = 4_900, number: String = "INV-20418") -> HistoryMessage {
        let amount = RecordFormat.value(units: cents, unit: "$", decimals: 2, locale: Locale(identifier: "en_US"))
        let stamp = BotRecordStamp(template: invoices, embed: 0,
                                   columns: ["customer": customer, "plan": plan, "amount": amount], units: cents)
        return message(id, at: time, cards: [card(
            title: "Invoice paid", color: green,
            fields: [Field(name: "customer", value: customer), Field(name: "plan", value: plan),
                     Field(name: "amount", value: amount), Field(name: "invoice", value: number)])],
            channel: BotChannelClass(kind: .record, records: [stamp]), agent: "billing-bot")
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
