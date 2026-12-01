// One active template's last 24 hours for a webhook session, from GET /api/sessions/:id/records.
// Buckets and series carry event counts, how many had an amount (`valued`) and the amount total
// as an integer scaled by `decimals`. `last_record_at` tells "nothing lately" from "never".
// Exports RecordChart, RecordChartLoadState and HibossAPI.recordCharts. Dependencies: Foundation.
import Foundation

public struct RecordChart: Codable, Equatable, Identifiable, Sendable {
    public struct Bucket: Codable, Equatable, Identifiable, Sendable {
        /// `YYYY-MM-DDTHH` in UTC.
        public let hour: String
        public let events: Int
        public let valued: Int
        public let valueUnits: Int64
        public var id: String { hour }
        enum CodingKeys: String, CodingKey { case hour, events, valued, valueUnits = "value_units" }

        public init(hour: String, events: Int, valued: Int = 0, valueUnits: Int64 = 0) {
            self.hour = hour
            self.events = events
            self.valued = valued
            self.valueUnits = valueUnits
        }
    }

    public struct Series: Codable, Equatable, Identifiable, Sendable {
        public let series: String
        public let events: Int
        public let valued: Int
        public let valueUnits: Int64
        public var id: String { series }
        enum CodingKeys: String, CodingKey { case series, events, valued, valueUnits = "value_units" }

        public init(series: String, events: Int, valued: Int = 0, valueUnits: Int64 = 0) {
            self.series = series
            self.events = events
            self.valued = valued
            self.valueUnits = valueUnits
        }
    }

    public let templateID: String
    public let name: String
    /// A display string: `$ € £ ¥` go before the number, anything else after it.
    public let unit: String
    public let decimals: Int
    /// False for a template that only counts events.
    public let hasValue: Bool
    /// 24 hourly buckets, oldest first.
    public let buckets: [Bucket]
    /// Value descending, then events.
    public let series: [Series]
    /// The hour of the template's most recent record, at any age; nil when it never had one.
    public let lastRecordAt: Date?
    /// The template's column order, when the server sends it (optional, outside the fixed contract).
    public let columns: [String]?
    public var id: String { templateID }

    enum CodingKeys: String, CodingKey {
        case templateID = "template_id", name, unit, decimals, hasValue = "has_value", buckets, series
        case lastRecordAt = "last_record_at", columns
    }

    public init(templateID: String, name: String, unit: String = "", decimals: Int = 0, hasValue: Bool = false,
                buckets: [Bucket], series: [Series] = [], lastRecordAt: Date? = nil, columns: [String]? = nil) {
        self.templateID = templateID
        self.name = name
        self.unit = unit
        self.decimals = max(0, min(decimals, 9))
        self.hasValue = hasValue
        self.buckets = buckets
        self.series = series
        self.lastRecordAt = lastRecordAt
        self.columns = columns
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let last = try? values.decodeIfPresent(String.self, forKey: .lastRecordAt)
        self.init(templateID: try values.decode(String.self, forKey: .templateID),
                  name: try values.decode(String.self, forKey: .name),
                  unit: (try? values.decodeIfPresent(String.self, forKey: .unit)) ?? "",
                  decimals: (try? values.decodeIfPresent(Int.self, forKey: .decimals)) ?? 0,
                  hasValue: (try? values.decodeIfPresent(Bool.self, forKey: .hasValue)) ?? false,
                  buckets: try values.decode([Bucket].self, forKey: .buckets),
                  series: (try? values.decodeIfPresent([Series].self, forKey: .series)) ?? [],
                  lastRecordAt: last.flatMap { ISO8601DateFormatter().date(from: $0) },
                  columns: try? values.decodeIfPresent([String].self, forKey: .columns))
    }

    /// Encodes the server's own shape, so a cached chart reads back through the same decoder.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(templateID, forKey: .templateID)
        try values.encode(name, forKey: .name)
        try values.encode(unit, forKey: .unit)
        try values.encode(decimals, forKey: .decimals)
        try values.encode(hasValue, forKey: .hasValue)
        try values.encode(buckets, forKey: .buckets)
        try values.encode(series, forKey: .series)
        try values.encodeIfPresent(lastRecordAt.map { ISO8601DateFormatter().string(from: $0) }, forKey: .lastRecordAt)
        try values.encodeIfPresent(columns, forKey: .columns)
    }

    /// The running total after each hour, in display units.
    var cumulative: [Double] {
        var sum: Int64 = 0
        let scale = pow(10, Double(decimals))
        return buckets.map { sum += $0.valueUnits; return Double(sum) / scale }
    }

    /// Events in the 24 hourly buckets.
    public var events: Int { buckets.reduce(0) { $0 + $1.events } }
    public var valued: Int { buckets.reduce(0) { $0 + $1.valued } }
    /// The 24-hour total, scaled by `decimals`.
    public var valueUnits: Int64 { buckets.reduce(0) { $0 + $1.valueUnits } }

    /// False for a template that has never had a record: the screens show no card for it.
    public var showsCard: Bool { lastRecordAt != nil || events > 0 }
    /// Had records before, none in the last 24 hours: the one-line quiet card.
    public var isQuiet: Bool { events == 0 }

    public var template: BotRecordTemplate { BotRecordTemplate(chart: self) }
    public func format(units: Int64) -> String { RecordFormat.value(units: units, unit: unit, decimals: decimals) }
}

/// What the chart cards show; screens load the charts themselves and pass this in.
public enum RecordChartLoadState: Equatable, Sendable {
    case loading
    case loaded([RecordChart])
    case failed

    /// The loaded charts that draw a card (a template that never had a record draws none).
    public var visibleCharts: [RecordChart] {
        if case let .loaded(charts) = self { return charts.filter(\.showsCard) }
        return []
    }

    /// The active templates, in chart order; nil while loading or after a failed first load.
    public var templates: [BotRecordTemplate]? {
        if case let .loaded(charts) = self { return charts.map(\.template) }
        return nil
    }
}

private struct RecordChartsResponse: Decodable {
    let charts: [RecordChart]
}

extension HibossAPI {
    /// One chart per active template, in creation order; empty for a channel without templates.
    public func recordCharts(sessionID: String) async throws -> [RecordChart] {
        let url = config.serverURL.appending(path: "api/sessions")
            .appendingPathComponent(sessionID).appendingPathComponent("records")
        return try await decode(RecordChartsResponse.self, from: url, context: "session records").charts
    }
}

extension OptionFlowStore {
    public var recordChartAPI: HibossAPI? { api as? HibossAPI }
}
