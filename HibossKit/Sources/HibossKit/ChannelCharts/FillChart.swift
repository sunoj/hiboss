// Hourly fill volume and realized USD values for a webhook session.
// The server reports integer ten-thousandths of a dollar, including priced coverage, and the hour
// of the channel's last fill ever (`last_fill_at`), which tells "no fills lately" from "never".
import Foundation

public struct FillChart: Codable, Equatable, Sendable {
    public struct Bucket: Codable, Equatable, Identifiable, Sendable {
        /// `YYYY-MM-DDTHH` in UTC.
        public let hour: String
        public let fills: Int
        public let priced: Int
        public let netUnits: Int64
        public var id: String { hour }
        enum CodingKeys: String, CodingKey { case hour, fills, priced, netUnits = "net_units" }

        public init(hour: String, fills: Int, priced: Int, netUnits: Int64) {
            self.hour = hour
            self.fills = fills
            self.priced = priced
            self.netUnits = netUnits
        }
    }

    public struct Provider: Codable, Equatable, Identifiable, Sendable {
        public let provider: String
        public let priced: Int
        public let fills: Int
        public let netUnits: Int64
        public var id: String { provider }
        enum CodingKeys: String, CodingKey { case provider, fills, priced, netUnits = "net_units" }

        public init(provider: String, priced: Int, fills: Int, netUnits: Int64) {
            self.provider = provider
            self.priced = priced
            self.fills = fills
            self.netUnits = netUnits
        }
    }

    public let buckets: [Bucket]
    public let providers: [Provider]
    /// The hour of the channel's most recent fill, at any age; nil when it never had one.
    public let lastFillAt: Date?

    enum CodingKeys: String, CodingKey { case buckets, providers, lastFillAt = "last_fill_at" }

    public init(buckets: [Bucket], providers: [Provider], lastFillAt: Date? = nil) {
        self.buckets = buckets
        self.providers = providers
        self.lastFillAt = lastFillAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        buckets = try values.decode([Bucket].self, forKey: .buckets)
        providers = try values.decode([Provider].self, forKey: .providers)
        let last = try? values.decodeIfPresent(String.self, forKey: .lastFillAt)
        lastFillAt = last.flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    /// Encodes the server's own shape, so a cached chart reads back through the same decoder.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(buckets, forKey: .buckets)
        try values.encode(providers, forKey: .providers)
        try values.encodeIfPresent(lastFillAt.map { ISO8601DateFormatter().string(from: $0) }, forKey: .lastFillAt)
    }

    var cumulative: [Double] {
        var sum: Int64 = 0
        return buckets.map { sum += $0.netUnits; return Double(sum) / 10_000 }
    }

    /// Fills in the 24 hourly buckets.
    public var fills: Int { buckets.reduce(0) { $0 + $1.fills } }
    public var priced: Int { buckets.reduce(0) { $0 + $1.priced } }
    public var unpriced: Int { max(0, fills - priced) }
    /// The 24-hour reported net in ten-thousandths of a dollar.
    public var netUnits: Int64 { buckets.reduce(0) { $0 + $1.netUnits } }
    public var net: Double { Double(netUnits) / 10_000 }

    /// False for a channel that has never had a fill: the screens show no chart card for it.
    public var showsCard: Bool { lastFillAt != nil || fills > 0 }
    /// Had fills before, none in the last 24 hours: the one-line empty card.
    public var isQuiet: Bool { fills == 0 }
}

/// What a fill chart card shows; screens that load the chart themselves pass this in.
public enum FillChartLoadState: Equatable, Sendable {
    case loading
    case loaded(FillChart)
    case failed
}

extension HibossAPI {
    public func fillChart(sessionID: String) async throws -> FillChart {
        let url = config.serverURL.appending(path: "api/sessions")
            .appendingPathComponent(sessionID).appendingPathComponent("fill-chart")
        return try await decode(FillChart.self, from: url, context: "session fill chart")
    }
}

extension OptionFlowStore {
    public var fillChartAPI: HibossAPI? { api as? HibossAPI }
}
