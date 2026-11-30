// Demo integration (webhook bot) channels for the bot-channel screen, selected by
// `HIBOSS_DEMO_BOT`: `trading` (the mockups: two "started" on two networks, a gas warning ×3,
// three fills, a chart with data), `quiet` (fills only days ago) and `alerts` (a plain alerting bot
// that never had a fill). `HIBOSS_DEMO_BOT_NOTIFY_FAILS=1` makes changing the notify level fail.
// All values are synthetic (0x5EED…, 0xF111…, 0x7E57…). Exports DemoBotChannel and the demo APIs.
// Dependencies: Foundation, HibossKit.

import Foundation
import HibossKit

enum DemoBotChannel {
    static let sessionID = "sess-bot"
    static var variant: String? {
        ProcessInfo.processInfo.environment["HIBOSS_DEMO_BOT"].flatMap { $0.isEmpty ? nil : $0 }
    }
    static var agentName: String { agentName(variant: variant) }
    static func agentName(variant: String?) -> String { variant == "alerts" ? "uptime-watch" : "px-filler" }

    static func appending(to messages: [HistoryMessage]) -> [HistoryMessage] {
        guard let variant else { return messages }
        switch variant {
        case "alerts": return messages + DemoBotAlerts.messages
        case "quiet": return messages + DemoBotFiller.messages(withFills: false)
        default: return messages + DemoBotFiller.messages(withFills: true)
        }
    }

    /// The filler has a registered avatar; the alerting bot has none, so it shows the bot glyph.
    static var agents: [BossAgent] {
        guard let variant else { return [] }
        let avatar = variant == "alerts" ? nil : AgentAvatarDemo.url
        return [BossAgent(id: "demo-bot", name: agentName, avatarURL: avatar, kind: "integration")]
    }

    /// The channel's inventory entry: a bot session has no project, only its sender's name.
    static var sessions: [ProjectSession] {
        guard variant != nil else { return [] }
        return [ProjectSession(id: sessionID, projectId: nil, projectSlug: nil, branch: nil, label: agentName,
                               agentName: agentName, status: "working",
                               lastSeenAt: Date().addingTimeInterval(-600).ISO8601Format())]
    }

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
            agentName: agentName, direction: "agent_to_boss", status: "delivered", priority: priority,
            metadata: MessageMetadata(options: [], source: "webhook", richContent: blocks.joined(separator: "\n\n"),
                                      channelClass: channel),
            createdAt: ago(seconds), sessionId: sessionID)
    }

    static func field(_ name: String, _ value: String, inline: Bool = true) -> [String: Any] {
        ["name": name, "value": value, "inline": inline]
    }

    static var chart: FillChart {
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let format = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))",
            timeZone: calendar.timeZone, calendar: calendar)
        // Hours back -> (fills, priced, net in ten-thousandths): 11 fills, 1 unpriced, +$0.4210.
        let hours: [Int: (Int, Int, Int64)] = [20: (2, 2, 610), 15: (1, 1, -100), 11: (2, 2, 900), 7: (1, 0, 0),
                                               5: (2, 2, 1035), 3: (1, 1, 277), 2: (1, 1, 888), 1: (1, 1, 600)]
        let trading = variant == nil || variant == "trading"
        let buckets = (0..<24).reversed().map { back -> FillChart.Bucket in
            let hour = now.addingTimeInterval(-Double(back) * 3600).formatted(format)
            let value = trading ? hours[back] ?? (0, 0, 0) : (0, 0, 0)
            return FillChart.Bucket(hour: hour, fills: value.0, priced: value.1, netUnits: value.2)
        }
        let providers = trading ? [FillChart.Provider(provider: "alpha", priced: 6, fills: 7, netUnits: 2611),
                                   FillChart.Provider(provider: "beta", priced: 4, fills: 4, netUnits: 1599)] : []
        let lastFill: Date? = switch variant {
        case "alerts": nil
        case "quiet": now.addingTimeInterval(-3 * 86_400)
        default: now.addingTimeInterval(-3600)
        }
        return FillChart(buckets: buckets, providers: providers, lastFillAt: lastFill)
    }
}

/// The trading filler from the mockups.
enum DemoBotFiller {
    static let executor = "0x5EED" + String(repeating: "0", count: 32) + "FEE1"
    static let filler = "0xF111" + String(repeating: "0", count: 32) + "EEF2"
    private static let hour: TimeInterval = 3600

    static func messages(withFills: Bool) -> [HistoryMessage] {
        var messages = [started("bot-start-bsc", ago: 5 * hour, network: "BSC (56)"),
                        started("bot-start-arb", ago: 5 * hour - 60, network: "Arbitrum (42161)"),
                        gas("bot-gas-bsc", ago: 5 * hour - 120, network: "BSC (56)", balance: "0.01402")]
        guard withFills else { return messages }
        messages += [fill("bot-fill-1", ago: 3 * hour, network: "BSC", pair: "USDT/ANTB", provider: "alpha",
                          net: "$0.0277", tail: "0cc3"),
                     fill("bot-fill-2", ago: 2.5 * hour, network: "Arbitrum", pair: "USDC/WETH", provider: "beta",
                          net: "$0.0888", tail: "0bb2"),
                     fill("bot-fill-3", ago: 2 * hour, network: "BSC", pair: "USDT/ANTB", provider: "alpha",
                          net: "$0.0619", tail: "0aa1"),
                     gas("bot-gas-arb-1", ago: 40 * 60, network: "Arbitrum (42161)", balance: "0.01201"),
                     gas("bot-gas-arb-2", ago: 25 * 60, network: "Arbitrum (42161)", balance: "0.01180"),
                     gas("bot-gas-arb-3", ago: 10 * 60, network: "Arbitrum (42161)", balance: "0.01161")]
        return messages
    }

    private static func started(_ id: String, ago seconds: TimeInterval, network: String) -> HistoryMessage {
        let f = DemoBotChannel.field
        return DemoBotChannel.message(id, ago: seconds, cards: [[
            "title": "px-filler started", "color": 0x2ECC71, "footer": "px-filler",
            "fields": [f("mode", "live (private send)", true), f("network", network, true),
                       f("executor", executor, true), f("filler", filler, true), f("send endpoints", "3", true),
                       f("daily loss cap", "$50", true), f("version", "0.1.51", true)],
        ]], channel: BotChannelClass(kind: .status))
    }

    private static func gas(_ id: String, ago seconds: TimeInterval, network: String, balance: String) -> HistoryMessage {
        DemoBotChannel.message(id, ago: seconds, cards: [[
            "title": "Executor gas balance low", "color": 0xFFA500,
            "description": "\(executor) holds \(balance) native · floor 0.01500 — top up \(executor)",
            "fields": [DemoBotChannel.field("network", network)],
        ]], channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high")
    }

    private static func fill(_ id: String, ago seconds: TimeInterval, network: String, pair: String,
                             provider: String, net: String, tail: String) -> HistoryMessage {
        let f = DemoBotChannel.field
        let tx = "0x7e57" + String(repeating: "0", count: 56) + tail
        return DemoBotChannel.message(id, ago: seconds, cards: [[
            "title": "Order Filled — \(network) | \(pair) | Profit \(net)", "color": 0x3498DB,
            "fields": [f("net", net, true), f("provider", provider, true),
                       f("order", "0x" + String(repeating: "0", count: 60) + tail, true), f("tx", tx, true)],
        ]], channel: BotChannelClass(kind: .fill))
    }
}

/// A plain alerting bot: coloured cards and text-only messages, no fills ever.
enum DemoBotAlerts {
    static var messages: [HistoryMessage] {
        let f = DemoBotChannel.field
        return [
            DemoBotChannel.message("bot-backup", ago: 6 * 3600, cards: [],
                                   text: "Nightly backup finished\n42 GB copied in 7 minutes.",
                                   channel: BotChannelClass(kind: .status)),
            DemoBotChannel.message("bot-disk", ago: 3 * 3600, cards: [],
                                   text: "Disk usage 91% on db-1\nVolume /data is above the 90% threshold.",
                                   channel: BotChannelClass(kind: .alert, severity: .warning), priority: "high"),
            DemoBotChannel.message("bot-down", ago: 50 * 60, cards: [[
                "title": "api.example.test is down", "color": 0xE53935,
                "description": "HTTP 503 from https://api.example.test/health for 3 checks in a row.",
                "fields": [f("service", "api", true), f("region", "eu-west", true)],
            ]], channel: BotChannelClass(kind: .alert, severity: .critical), priority: "critical"),
            DemoBotChannel.message("bot-up", ago: 20 * 60, cards: [[
                "title": "api.example.test is up", "color": 0x2ECC71,
                "description": "Recovered after 30 minutes of downtime.",
                "fields": [f("service", "api", true), f("region", "eu-west", true)],
            ]], channel: BotChannelClass(kind: .status)),
        ]
    }
}

private final class DemoNotifyLevel: @unchecked Sendable {
    static let shared = DemoNotifyLevel()
    private let lock = NSLock()
    private var level = ChannelNotifyLevel.default

    var value: ChannelNotifyLevel {
        get { lock.withLock { level } }
        set { lock.withLock { level = newValue } }
    }
}

extension DemoBossAPI: FillChartServing, ChannelNotifyServing {
    func fillChart(sessionID: String) async throws -> FillChart { DemoBotChannel.chart }

    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel { DemoNotifyLevel.shared.value }

    @discardableResult
    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel {
        try await Task.sleep(for: .milliseconds(300))
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_BOT_NOTIFY_FAILS"] == "1" {
            throw DemoConnectionError.failed
        }
        DemoNotifyLevel.shared.value = level
        return level
    }
}
