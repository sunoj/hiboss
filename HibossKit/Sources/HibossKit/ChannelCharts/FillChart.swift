// Hourly fill volume and realized USD values for a webhook session.
// The server reports integer ten-thousandths of a dollar, including priced coverage.
import Foundation

struct FillChart: Decodable {
    struct Bucket: Decodable, Identifiable {
        let hour: String
        let fills: Int
        let priced: Int
        let netUnits: Int64
        var id: String { hour }
        enum CodingKeys: String, CodingKey { case hour, fills, priced, netUnits = "net_units" }
    }

    struct Provider: Decodable, Identifiable {
        let provider: String
        let priced: Int
        let fills: Int
        let netUnits: Int64
        var id: String { provider }
        enum CodingKeys: String, CodingKey { case provider, fills, priced, netUnits = "net_units" }
    }

    let buckets: [Bucket]
    let providers: [Provider]
    var cumulative: [Double] {
        var sum: Int64 = 0
        return buckets.map { sum += $0.netUnits; return Double(sum) / 10_000 }
    }
}

extension HibossAPI {
    func fillChart(sessionID: String) async throws -> FillChart {
        let url = config.serverURL.appending(path: "api/sessions")
            .appendingPathComponent(sessionID).appendingPathComponent("fill-chart")
        return try await decode(FillChart.self, from: url, context: "session fill chart")
    }
}

extension OptionFlowStore {
    public var fillChartAPI: HibossAPI? { api as? HibossAPI }
}
