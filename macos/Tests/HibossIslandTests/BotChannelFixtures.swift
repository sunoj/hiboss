// Synthetic bot-channel messages and record charts for the Mac bot-channel tests and renders, from
// made-up bots: deploy-bot (Deploy started, a slow-rollout warning ×3, Deploy finished records for
// Deploys and a Deploy failed record for the count-only Failed deploys), billing-bot (Invoice paid
// records in $, a declined card) and uptime-watch (alerts and status, no templates).
// Synthetic values only. Dependencies: Foundation, HibossKit.

import Foundation
import HibossKit

enum BotChannelFixtures {
    static let sessionID = "bot-session"
    static let wallet = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    static let now = ISO8601DateFormatter().date(from: "2026-11-30T15:00:00Z")!
    static let deploys = "tpl-deploys"
    static let failed = "tpl-failed"
    static let invoices = "tpl-invoices"

    static func message(_ id: String, at time: String, cards: [[String: Any]], text: String? = nil,
                        channel: BotChannelClass? = nil, priority: String = "normal",
                        agent: String = "deploy-bot") -> HistoryMessage {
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

    static func rollout(_ id: String, at time: String, progress: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Rollout slow", color: 0xFFA500,
            description: "worker rollout at \(progress) after 10 minutes; signer \(wallet)",
            fields: [("service", "worker")])], channel: BotChannelClass(kind: .alert, severity: .warning))
    }

    static func started(_ id: String, at time: String, service: String, build: String) -> HistoryMessage {
        message(id, at: time, cards: [card(
            title: "Deploy started", color: 0x2ECC71,
            fields: [("service", service), ("build", build), ("mode", "blue-green"), ("signer", wallet),
                     ("replicas", "3"), ("version", "2.4.0")],
            footer: "deploy-bot")], channel: BotChannelClass(kind: .status))
    }

    static func deploy(_ id: String, at time: String, service: String, build: String, seconds: Int64) -> HistoryMessage {
        let duration = "\(seconds) s"
        let stamp = BotRecordStamp(template: deploys, embed: 0,
                                   columns: ["service": service, "build": build, "duration": duration], units: seconds)
        return message(id, at: time, cards: [card(
            title: "Deploy finished | \(service) | \(duration)", color: 0x3498DB,
            fields: [("service", service), ("build", build), ("duration", duration), ("region", "eu-west")])],
            channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    static func deployFailed(_ id: String, at time: String, service: String, build: String) -> HistoryMessage {
        let stamp = BotRecordStamp(template: failed, embed: 0, columns: ["service": service, "build": build])
        return message(id, at: time, cards: [card(
            title: "Deploy failed", color: 0x3498DB, fields: [("service", service), ("build", build)])],
            channel: BotChannelClass(kind: .record, records: [stamp]))
    }

    /// deploy-bot from the mockups; `records: false` drops the records (quiet variant).
    static func deployBot(records: Bool = true) -> [HistoryMessage] {
        var messages = [
            started("s-1280", at: "2026-11-30T09:29:00Z", service: "api", build: "#1280"),
            rollout("w1", at: "2026-11-30T10:50:00Z", progress: "40%"),
            rollout("w2", at: "2026-11-30T11:05:00Z", progress: "55%"),
            rollout("w3", at: "2026-11-30T11:20:00Z", progress: "60%"),
            started("s-1288", at: "2026-11-30T14:18:00Z", service: "api", build: "#1288"),
        ]
        if records {
            messages += [
                deployFailed("x1", at: "2026-11-30T11:30:00Z", service: "web", build: "#1281"),
                deploy("d1", at: "2026-11-30T13:58:00Z", service: "worker", build: "#1285", seconds: 51),
                deploy("d2", at: "2026-11-30T14:05:00Z", service: "web", build: "#1286", seconds: 38),
                deploy("d3", at: "2026-11-30T14:12:00Z", service: "api", build: "#1287", seconds: 42),
            ]
        }
        return messages
    }

    static func billingBot() -> [HistoryMessage] {
        func invoice(_ id: String, _ time: String, _ customer: String, _ plan: String, _ amount: String,
                     _ cents: Int64, _ number: String) -> HistoryMessage {
            let stamp = BotRecordStamp(template: invoices, embed: 0,
                                       columns: ["customer": customer, "plan": plan, "amount": amount], units: cents)
            return message(id, at: time, cards: [card(
                title: "Invoice paid", color: 0x2ECC71,
                fields: [("customer", customer), ("plan", plan), ("amount", amount), ("invoice", number)])],
                channel: BotChannelClass(kind: .record, records: [stamp]), agent: "billing-bot")
        }
        return [
            invoice("i1", "2026-11-30T13:41:00Z", "Blue Fern Co.", "Starter", "$9.00", 900, "INV-20416"),
            invoice("i2", "2026-11-30T14:02:00Z", "Northwind Labs", "Team", "$149.00", 14_900, "INV-20417"),
            invoice("i3", "2026-11-30T14:16:00Z", "Acme Studio", "Pro", "$49.00", 4_900, "INV-20418"),
            message("c1", at: "2026-11-30T13:55:00Z", cards: [card(
                title: "Card declined", color: 0xFFA500, description: "Northwind Labs renewal failed; retry scheduled.",
                fields: [("customer", "Northwind Labs"), ("plan", "Team")])],
                channel: BotChannelClass(kind: .alert, severity: .warning), agent: "billing-bot"),
            message("r1", at: "2026-11-30T12:30:00Z", cards: [card(
                title: "Refund issued", color: 0x2ECC71, fields: [("customer", "Blue Fern Co."), ("amount", "$9.00")])],
                channel: BotChannelClass(kind: .status), agent: "billing-bot"),
        ]
    }

    /// A plain alerting bot (uptime checks): text and coloured embeds, no templates.
    static func alertsOnly() -> [HistoryMessage] {
        let agent = "uptime-watch"
        return [
            message("u1", at: "2026-11-30T09:12:00Z", cards: [card(
                title: "Backup finished", color: 0x3B82F6, fields: [("service", "db-primary"), ("size", "42 GB")])],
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
}
