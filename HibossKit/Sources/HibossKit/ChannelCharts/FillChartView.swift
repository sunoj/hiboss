// Session header charts shared by iOS and macOS. Refreshes follow the active message stream.
// Each provider row shows its reported net and coverage within the same hourly window.
import SwiftUI
import Charts

public struct FillChartView: View {
    private let api: HibossAPI
    private let sessionID: String
    private let revision: String
    @State private var chart: FillChart?
    @State private var failed = false
    @State private var attempt = 0

    public init(api: HibossAPI, sessionID: String, revision: String) {
        self.api = api
        self.sessionID = sessionID
        self.revision = revision
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if failed {
                Button(kitL("Retry fill charts")) { attempt += 1 }
            }
            if let chart {
                if chart.providers.isEmpty {
                    Text(kitL("No fills in the last 24 hours")).font(.caption)
                } else {
                    charts(chart)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(sessionID)/\(revision)/\(attempt)") {
            do {
                let result = try await api.fillChart(sessionID: sessionID)
                guard !Task.isCancelled else { return }
                chart = result
                failed = false
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func charts(_ chart: FillChart) -> some View {
        let values = chart.cumulative
        let priced = chart.buckets.reduce(0) { $0 + $1.priced }
        let fills = chart.buckets.reduce(0) { $0 + $1.fills }
        return VStack(alignment: .leading, spacing: 8) {
            Text(kitL("Last 24 hourly buckets · UTC")).font(.caption).foregroundStyle(.secondary)
            if priced > 0 {
                Text(kitL("Reported net · \(money(values.last ?? 0))")).font(.headline)
                Chart(Array(values.enumerated()), id: \.offset) { point in
                    LineMark(x: .value("Hour", point.offset), y: .value("USD", point.element))
                }
                .chartXAxis(.hidden).frame(height: 62)
            }
            Text(kitL("Hourly fills · \(fills)")).font(.headline)
            Chart(chart.buckets) { point in
                BarMark(x: .value("Hour UTC", point.hour), y: .value("Fills", point.fills))
            }
            .chartXAxis(.hidden).frame(height: 54)
            if priced < fills { Text(kitL("Unpriced fills · \(fills - priced)")).font(.caption) }
            ForEach(chart.providers) { row in
                HStack {
                    Text(verbatim: row.provider)
                    Spacer()
                    Text(verbatim: row.priced == 0 ? "—" : money(Double(row.netUnits) / 10_000))
                }.font(.caption).monospacedDigit()
            }
        }.padding(.vertical, 8)
    }

    private func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(4)))
    }
}
