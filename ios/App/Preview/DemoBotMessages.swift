// Demo bot-channel messages from three made-up bots: deploy-bot (Rollback started ×3, Deploy started,
// a slow rollout warning ×3, Deploy finished records for Deploys, a Deploy failed record), billing-bot (Invoice
// paid records, a declined card, a refund, a payout-wallet warning with an address) and
// uptime-watch (alerts and status, no templates). Synthetic values only (0x5EED…).
// Exports DemoBotMessages. Dependencies: Foundation, HibossKit, DemoBotChannel.

import Foundation
import HibossKit

enum DemoBotMessages {
    static let deploys = "tpl-deploys"
    static let failed = "tpl-failed"
    static let invoices = "tpl-invoices"
    static let wallet = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    private static let hour: TimeInterval = 3600

    static func ago(_ seconds: TimeInterval) -> String {
        Date().addingTimeInterval(-seconds).ISO8601Format()
    }

    /// One webhook message with one card per entry in `cards`, plus optional loose text.
    static func message(_ id: String, ago seconds: TimeInterval, cards: [[String: Any]], text: String? = nil,
                        channel: BotChannelClass, priority: String = "normal") -> HistoryMessage {
        var blocks = cards.map { card -> String in
            let data = (try? JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])) ?? Data()
            return "```hiboss-embed\n\(String(decoding: data, as: UTF8.self))\n```"
        }
        if let text { blocks.insert(text, at: 0) }
        return HistoryMessage(
            id: MessageID(rawValue: id), body: (cards.first?["title"] as? String) ?? text ?? "",
            agentName: DemoBotChannel.agentName, direction: "agent_to_boss", status: "delivered", priority: priority,
            metadata: MessageMetadata(options: [], source: "webhook", richContent: blocks.joined(separator: "\n\n"),
                                      channelClass: channel),
            createdAt: ago(seconds), sessionId: DemoBotChannel.sessionID)
    }

    static func field(_ name: String, _ value: String, inline: Bool = true) -> [String: Any] {
        ["name": name, "value": value, "inline": inline]
    }

    static func deploy(withRecords: Bool) -> [HistoryMessage] {
        var messages = [started("bot-start-api", ago: 5 * hour, service: "api", build: "#1280"),
                        rollout("bot-slow-1", ago: 4 * hour, progress: "40%"),
                        rollout("bot-slow-2", ago: 4 * hour - 900, progress: "55%"),
                        rollout("bot-slow-3", ago: 4 * hour - 1800, progress: "60%")]
        guard withRecords else { return messages }
        messages = [rollback("bot-rollback-1", ago: 7 * hour, service: "web", from: "#1279", to: "#1278"),
                    rollback("bot-rollback-2", ago: 6.5 * hour, service: "api", from: "#1277", to: "#1276"),
                    rollback("bot-rollback-3", ago: 6 * hour, service: "worker", from: "#1275", to: "#1274")] + messages
        messages += [failedDeploy("bot-failed-1", ago: 3 * hour, service: "web", build: "#1281"),
                     finished("bot-deploy-1", ago: 50 * 60, service: "worker", build: "#1285", seconds: 51),
                     finished("bot-deploy-2", ago: 43 * 60, service: "web", build: "#1286", seconds: 38),
                     finished("bot-deploy-3", ago: 36 * 60, service: "api", build: "#1287", seconds: 42),
                     started("bot-start-1288", ago: 30 * 60, service: "api", build: "#1288")]
        return messages
    }

    private static func started(_ id: String, ago seconds: TimeInterval, service: String, build: String) -> HistoryMessage {
        message(id, ago: seconds, cards: [[
            "title": "Deploy started", "color": 0x2ECC71, "footer": "deploy-bot",
            "fields": [field("service", service), field("build", build), field("mode", "blue-green"),
                       field("signer", wallet), field("replicas", "3"), field("version", "2.4.0")],
        ]], channel: BotChannelClass(kind: .status))
    }

    /// Status messages the demo's suggested "Rollbacks" tracked event would count.
    private static func rollback(_ id: String, ago seconds: TimeInterval, service: String, from: String,
                                 to: String) -> HistoryMessage {
        message(id, ago: seconds, cards: [[
            "title": "Rollback started", "color": 0x95A5A6,
            "fields": [field("service", service), field("from", from), field("to", to)],
        ]], channel: BotChannelClass(kind: .status))
    }

    private static func rollout(_ id: String, ago seconds: TimeInterval, progress: String) -> HistoryMessage {
        message(id, ago: seconds, cards: [[
            "title": "Rollout slow", "color": 0xFFA500,
            "description": "worker rollout at \(progress) after 10 minutes; signer \(wallet)",
            "fields": [field("service", "worker")],
        ]], channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high")
    }

    private static func finished(_ id: String, ago seconds: TimeInterval, service: String, build: String,
                                 seconds duration: Int64) -> HistoryMessage {
        let text = "\(duration) s"
        let stamp = BotRecordStamp(template: deploys, embed: 0,
                                   columns: ["service": service, "build": build, "duration": text], units: duration)
        return message(id, ago: seconds, cards: [[
            "title": "Deploy finished | \(service) | \(text)", "color": 0x3498DB,
            "fields": [field("service", service), field("build", build), field("duration", text),
                       field("region", "eu-west")],
        ]], channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    private static func failedDeploy(_ id: String, ago seconds: TimeInterval, service: String, build: String) -> HistoryMessage {
        let stamp = BotRecordStamp(template: failed, embed: 0, columns: ["service": service, "build": build])
        return message(id, ago: seconds, cards: [[
            "title": "Deploy failed", "color": 0x3498DB,
            "fields": [field("service", service), field("build", build)],
        ]], channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    static var billing: [HistoryMessage] {
        [invoice("bot-inv-1", ago: 70 * 60, customer: "Blue Fern Co.", plan: "Starter", amount: ("$9.00", 900), number: "INV-20416"),
         invoice("bot-inv-2", ago: 50 * 60, customer: "Northwind Labs", plan: "Team", amount: ("$149.00", 14_900), number: "INV-20417"),
         invoice("bot-inv-3", ago: 35 * 60, customer: "Acme Studio", plan: "Pro", amount: ("$49.00", 4_900), number: "INV-20418"),
         message("bot-declined", ago: 45 * 60, cards: [[
             "title": "Card declined", "color": 0xFFA500,
             "description": "Northwind Labs renewal failed; retry scheduled.",
             "fields": [field("customer", "Northwind Labs"), field("plan", "Team")],
         ]], channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high"),
         message("bot-refund", ago: 3 * hour, cards: [[
             "title": "Refund issued", "color": 0x2ECC71,
             "fields": [field("customer", "Blue Fern Co."), field("amount", "$9.00")],
         ]], channel: BotChannelClass(kind: .status)),
         message("bot-payout", ago: 5 * hour, cards: [[
             "title": "Payout wallet low", "color": 0xFFA500,
             "description": "\(wallet) holds 0.0116 ETH · floor 0.0150",
             "fields": [field("network", "Base")],
         ]], channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high")]
    }

    private static func invoice(_ id: String, ago seconds: TimeInterval, customer: String, plan: String,
                                amount: (text: String, cents: Int64), number: String) -> HistoryMessage {
        let stamp = BotRecordStamp(template: invoices, embed: 0,
                                   columns: ["customer": customer, "plan": plan, "amount": amount.text], units: amount.cents)
        return message(id, ago: seconds, cards: [[
            "title": "Invoice paid", "color": 0x2ECC71,
            "fields": [field("customer", customer), field("plan", plan), field("amount", amount.text),
                       field("invoice", number)],
        ]], channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    /// A plain alerting bot: coloured cards and text-only messages, no templates.
    static var alerts: [HistoryMessage] {
        [message("bot-backup", ago: 6 * hour, cards: [], text: "Nightly backup finished\n42 GB copied in 7 minutes.",
                 channel: BotChannelClass(kind: .status)),
         message("bot-disk", ago: 3 * hour, cards: [], text: "Disk usage 91% on db-1\nVolume /data is above the 90% threshold.",
                 channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high"),
         message("bot-down", ago: 50 * 60, cards: [[
             "title": "api.example.test is down", "color": 0xE53935,
             "description": "HTTP 503 from https://api.example.test/health for 3 checks in a row.",
             "fields": [field("service", "api"), field("region", "eu-west")],
         ]], channel: BotChannelClass(kind: .alert, severity: .critical), priority: "critical"),
         message("bot-up", ago: 20 * 60, cards: [[
             "title": "api.example.test is up", "color": 0x2ECC71,
             "description": "Recovered after 30 minutes of downtime.",
             "fields": [field("service", "api"), field("region", "eu-west")],
         ]], channel: BotChannelClass(kind: .status))]
    }
}
