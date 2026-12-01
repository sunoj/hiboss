// Synthetic record charts for the Mac bot-channel tests and renders: Deploys (duration in s by
// service), Failed deploys (counts only), Invoices ($ by plan), a quiet Deploys chart and a template
// that never recorded. 24 hours ending 2026-11-30T14 UTC. Dependencies: Foundation, HibossKit.

import Foundation
import HibossKit

enum BotChannelChartFixtures {
    private typealias Fx = BotChannelFixtures

    static func buckets(_ counts: [Int], units: Int64 = 0) -> [RecordChart.Bucket] {
        counts.enumerated().map { index, count in
            let hour = (15 + index) % 24
            let day = index < 9 ? 29 : 30
            return RecordChart.Bucket(hour: String(format: "2026-11-%02dT%02d", day, hour), // i18n-exempt: data key
                                      events: count, valued: units == 0 ? 0 : count, valueUnits: Int64(count) * units)
        }
    }

    static var deploys: RecordChart {
        RecordChart(templateID: Fx.deploys, name: "Deploys", unit: "s", hasValue: true, // i18n-exempt: fixture data
                    buckets: buckets([1, 0, 0, 0, 1, 2, 3, 5, 6, 4, 5, 7, 6, 4, 5, 6, 3, 4, 5, 3, 2, 1, 1, 0], units: 43),
                    series: [.init(series: "api", events: 31, valued: 31, valueUnits: 1_333),
                             .init(series: "web", events: 24, valued: 24, valueUnits: 1_032),
                             .init(series: "worker", events: 19, valued: 19, valueUnits: 817)],
                    lastRecordAt: ISO8601DateFormatter().date(from: "2026-11-30T14:00:00Z"))
    }

    static var failedDeploys: RecordChart {
        RecordChart(templateID: Fx.failed, name: "Failed deploys", // i18n-exempt: fixture data
                    buckets: buckets([0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0]),
                    series: [.init(series: "api", events: 2), .init(series: "web", events: 1)],
                    lastRecordAt: ISO8601DateFormatter().date(from: "2026-11-30T11:00:00Z"))
    }

    static var invoices: RecordChart {
        RecordChart(templateID: Fx.invoices, name: "Invoices", unit: "$", decimals: 2, hasValue: true, // i18n-exempt: fixture data
                    buckets: buckets([0, 1, 0, 0, 0, 0, 1, 2, 1, 2, 1, 3, 2, 1, 2, 1, 2, 1, 2, 1, 1, 0, 1, 3], units: 5_380),
                    series: [.init(series: "Pro", events: 14, valued: 14, valueUnits: 68_600),
                             .init(series: "Team", events: 4, valued: 4, valueUnits: 59_600),
                             .init(series: "Starter", events: 7, valued: 7, valueUnits: 6_300)],
                    lastRecordAt: ISO8601DateFormatter().date(from: "2026-11-30T14:00:00Z"))
    }

    /// Deploys, quiet for three days.
    static var quietDeploys: RecordChart {
        RecordChart(templateID: Fx.deploys, name: "Deploys", unit: "s", hasValue: true, // i18n-exempt: fixture data
                    buckets: buckets(Array(repeating: 0, count: 24)),
                    lastRecordAt: ISO8601DateFormatter().date(from: "2026-11-27T09:00:00Z"))
    }

    /// An active template that has never matched: it draws no card.
    static var neverRecorded: RecordChart {
        RecordChart(templateID: "tpl-refunds", name: "Refunds", unit: "$", decimals: 2, hasValue: true, // i18n-exempt: fixture data
                    buckets: buckets(Array(repeating: 0, count: 24)))
    }
}
