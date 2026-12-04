// Demo integration (webhook bot) channels for the bot-channel screen, selected by `HIBOSS_DEMO_BOT`:
// `deploy` (deploy-bot with two active templates, Deploys and the count-only Failed deploys),
// `billing` (billing-bot, Invoices in $), `counts` (deploy-bot with only Failed deploys active, so
// its Deploy finished messages read as status), `quiet` (Deploys quiet for 3 days) and `alerts`
// (uptime-watch, no templates). `HIBOSS_DEMO_BOT_NOTIFY_FAILS=1` makes changing the notify level
// fail. Handled alerts live in memory (LocalChannelAlertsService). All values are synthetic (0x5EED…).
// Exports DemoBotChannel and the demo APIs.
// Dependencies: Foundation, HibossKit, DemoBotMessages.

import Foundation
import HibossKit

enum DemoBotChannel {
    static let sessionID = "sess-bot"
    static var variant: String? {
        ProcessInfo.processInfo.environment["HIBOSS_DEMO_BOT"].flatMap { $0.isEmpty ? nil : $0 }
    }
    static var agentName: String { agentName(variant: variant) }
    static func agentName(variant: String?) -> String {
        switch variant {
        case "alerts": "uptime-watch"
        case "billing": "billing-bot"
        default: "deploy-bot"
        }
    }

    /// Each demo launch starts from the defaults (All, the first card open, the rest folded); once
    /// per process, so a later demo API instance never resets the open screen.
    private static let resetStoredState: Void = {
        for key in ["bot-channel.filter.\(sessionID)", "bot-channel.chart-folds.\(sessionID)",
                    "tracked-events.dismissed.\(sessionID)"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }()

    static func appending(to messages: [HistoryMessage]) -> [HistoryMessage] {
        guard let variant else { return messages }
        _ = resetStoredState
        switch variant {
        case "alerts": return messages + DemoBotMessages.alerts
        case "billing": return messages + DemoBotMessages.billing
        case "quiet": return messages + DemoBotMessages.deploy(withRecords: false)
        default: return messages + DemoBotMessages.deploy(withRecords: true)
        }
    }

    /// deploy-bot and billing-bot have a registered avatar; the alerting bot shows the bot glyph.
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

    /// The charts GET /records would answer for the variant, in template creation order.
    static var charts: [RecordChart] {
        switch variant {
        case "alerts": []
        case "billing": [DemoBotCharts.invoices]
        case "counts": [DemoBotCharts.failedDeploys]
        case "quiet": [DemoBotCharts.quietDeploys]
        default: [DemoBotCharts.deploys, DemoBotCharts.failedDeploys]
        }
    }
}

/// 24 synthetic hourly buckets ending at the current UTC hour.
enum DemoBotCharts {
    static func buckets(_ counts: [Int: Int], units: Int64 = 0) -> [RecordChart.Bucket] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let format = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))",
            timeZone: calendar.timeZone, calendar: calendar)
        let now = Date()
        return (0..<24).reversed().map { back in
            let events = counts[back] ?? 0
            return RecordChart.Bucket(hour: now.addingTimeInterval(-Double(back) * 3600).formatted(format),
                                      events: events, valued: units == 0 ? 0 : events, valueUnits: Int64(events) * units)
        }
    }

    static var deploys: RecordChart {
        let counts = [22: 1, 18: 1, 17: 2, 16: 3, 15: 5, 14: 6, 13: 4, 12: 5, 11: 7, 10: 6, 9: 4, 8: 5, 7: 6, 6: 3,
                      5: 4, 4: 5, 3: 3, 2: 2, 1: 1, 0: 3]
        return RecordChart(templateID: DemoBotMessages.deploys, name: "Deploys", unit: "s", hasValue: true,
                           buckets: buckets(counts, units: 43),
                           series: [.init(series: "api", events: 31, valued: 31, valueUnits: 1_333),
                                    .init(series: "web", events: 24, valued: 24, valueUnits: 1_032),
                                    .init(series: "worker", events: 19, valued: 19, valueUnits: 817)],
                           lastRecordAt: Date().addingTimeInterval(-3600))
    }

    static var failedDeploys: RecordChart {
        RecordChart(templateID: DemoBotMessages.failed, name: "Failed deploys", buckets: buckets([16: 1, 12: 1, 3: 1]),
                    series: [.init(series: "api", events: 2), .init(series: "web", events: 1)],
                    lastRecordAt: Date().addingTimeInterval(-3 * 3600))
    }

    static var invoices: RecordChart {
        let counts = [22: 1, 17: 1, 16: 2, 15: 1, 14: 2, 13: 1, 12: 3, 11: 2, 10: 1, 9: 2, 8: 1, 7: 2, 6: 1, 5: 2,
                      4: 1, 3: 1, 1: 1, 0: 3]
        return RecordChart(templateID: DemoBotMessages.invoices, name: "Invoices", unit: "$", decimals: 2, hasValue: true,
                           buckets: buckets(counts, units: 5_380),
                           series: [.init(series: "Pro", events: 14, valued: 14, valueUnits: 68_600),
                                    .init(series: "Team", events: 4, valued: 4, valueUnits: 59_600),
                                    .init(series: "Starter", events: 7, valued: 7, valueUnits: 6_300)],
                           lastRecordAt: Date().addingTimeInterval(-600))
    }

    static var quietDeploys: RecordChart {
        RecordChart(templateID: DemoBotMessages.deploys, name: "Deploys", unit: "s", hasValue: true, buckets: buckets([:]),
                    lastRecordAt: Date().addingTimeInterval(-3 * 86_400))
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

extension DemoBossAPI: RecordChartServing, ChannelNotifyServing {
    /// The variant's charts for the templates that are on right now (turning one off drops its card).
    func recordCharts(sessionID: String) async throws -> [RecordChart] {
        DemoBotChannel.charts.filter { DemoTemplates.shared.isActive($0.templateID) }
    }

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

/// The demo's handled state: in memory, from the variant's alerts.
private enum DemoChannelAlerts {
    static let service = LocalChannelAlertsService(messages: DemoBotChannel.appending(to: []),
                                                   channels: [DemoBotChannel.sessionID])
}

extension DemoBossAPI: ChannelAlertsServing {
    func channelAlerts() async throws -> [ChannelAlertEntry] {
        try await DemoChannelAlerts.service.channelAlerts()
    }

    func markChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await DemoChannelAlerts.service.markChannelAlertHandled(messageID, sessionID: sessionID)
    }

    func markAllChannelAlertsHandled(sessionID: String) async throws -> ChannelAlertEntry {
        try await DemoChannelAlerts.service.markAllChannelAlertsHandled(sessionID: sessionID)
    }

    func unmarkChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await DemoChannelAlerts.service.unmarkChannelAlertHandled(messageID, sessionID: sessionID)
    }
}
