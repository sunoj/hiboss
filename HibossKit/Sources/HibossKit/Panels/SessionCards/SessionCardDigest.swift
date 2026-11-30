// Pure digests of a card's metrics and charts, and the per-shape digest a card draws.
// Missing values read as a dash, never as zero; a gap in a series stays a gap.
// Exports: SessionCardDigest, CardMetricReading, CardSeriesReading and the metric digests.
// Dependencies: PanelFixture, PanelDashboardContent, PanelGlance and the table digests.

import Foundation

public struct CardMetricReading: Equatable, Sendable {
    public let label: String
    /// The formatted value, or "—" when the state has none yet.
    public let value: String
    public let unit: String?
    /// "6.8 GiB": the value with its unit.
    public var text: String { [value, unit].compactMap { $0 }.joined(separator: " ") }

    init(_ element: PanelElement, state: PanelValue) {
        let props = resolvedWebLeafDefinition(element.props, state: state)
        label = element.props["label"]?.string ?? kitL("Metric")
        unit = element.props["unit"]?.string
        let raw = props["value"]
        value = raw.map { $0 == .null ? "—" : $0.formattedText }.flatMap { $0.isEmpty ? nil : $0 } ?? "—"
    }
}

public struct CardSeriesReading: Equatable, Sendable {
    public let label: String
    public let unit: String?
    /// `nil` is a gap, never a zero.
    public let values: [Double?]
    public let isBar: Bool
    /// The latest reading with its unit, e.g. "202 MB/s", or nil when the series has none.
    public var latest: String? {
        guard let value = values.last(where: { $0 != nil }) ?? nil else { return nil }
        return [value.formatted(), unit].compactMap { $0 }.joined(separator: " ")
    }

    init?(fixture: PanelFixture, state: PanelValue) {
        guard let series = PanelDashboardContent(fixture: fixture, state: state).series else { return nil }
        label = series.label
        unit = series.unit
        values = series.values
        isBar = series.isBar
    }
}

public struct ProgressDigest: Equatable, Sendable {
    /// 0...1, or nil while the value is missing.
    public let fraction: Double?
    public let label: String
    public let metrics: [CardMetricReading]
    public let series: CardSeriesReading?
}

public struct SeriesDigest: Equatable, Sendable {
    public let headline: CardMetricReading?
    public let secondary: [CardMetricReading]
    /// The authored "of N" metric, e.g. "4 of 4", when the spec has one.
    public let denominator: CardMetricReading?
    public let series: CardSeriesReading?
}

public struct MonitorDigest: Equatable, Sendable {
    public let stage: String?
    public let metrics: [CardMetricReading]
    public let series: CardSeriesReading?
}

public struct OtherDigest: Equatable, Sendable {
    public let headline: String?
    public let headlineLabel: String?
    public let caption: String?
    public let chart: PanelMiniChart?
}

public enum SessionCardDigest: Equatable, Sendable {
    case checklist(ChecklistDigest)
    case testSuite(TestSuiteDigest)
    case progress(ProgressDigest)
    case series(SeriesDigest)
    case monitor(MonitorDigest)
    case other(OtherDigest)

    public init(fixture: PanelFixture, state: PanelValue) {
        let elements = PanelDashboardContent.orderedElements(in: fixture.spec)
        let metrics = elements.filter { $0.type == "Metric" }.map { CardMetricReading($0, state: state) }
        let series = CardSeriesReading(fixture: fixture, state: state)
        switch fixture.cardShape {
        case .checklist: self = .checklist(ChecklistDigest(fixture: fixture, state: state))
        case .testSuite: self = .testSuite(TestSuiteDigest(fixture: fixture, state: state))
        case .progress:
            let progress = PanelDashboardContent(fixture: fixture, state: state).progress
            let element = elements.first(where: PanelCardShape.isRangedProgress)
            self = .progress(ProgressDigest(
                fraction: progress?.fraction, label: element?.props["label"]?.string ?? kitL("Progress"),
                metrics: Array(metrics.prefix(3)), series: series))
        case .series:
            let counted = elements.firstIndex(where: PanelCardShape.isCountMetric)
                .map { CardMetricReading(elements[$0], state: state) }
            let others = metrics.filter { $0 != counted }
            self = .series(SeriesDigest(headline: others.first, secondary: Array(others.dropFirst().prefix(2)),
                                        denominator: counted, series: series))
        case .monitor:
            self = .monitor(MonitorDigest(stage: Self.stage(fixture: fixture, elements: elements, state: state),
                                          metrics: Array(metrics.prefix(3)), series: series))
        case .other:
            let glance = PanelGlance(fixture: fixture, state: state)
            self = .other(OtherDigest(headline: glance.headline, headlineLabel: glance.headlineLabel,
                                      caption: glance.caption, chart: glance.chart))
        }
    }

    public var shape: PanelCardShape {
        switch self {
        case .checklist: .checklist
        case .testSuite: .testSuite
        case .progress: .progress
        case .series: .series
        case .monitor: .monitor
        case .other: .other
        }
    }

    /// The producer's stage: the summary stage, the bound `/task/stage`, or the first Status message.
    /// A Status labelled "Freshness" is producer text about time and is never used; the host says that.
    static func stage(fixture: PanelFixture, elements: [PanelElement], state: PanelValue) -> String? {
        if let stage = fixture.summary?.stage { return stage }
        if let bound = panelValue(at: "/task/stage", in: state)?.string, !bound.isEmpty { return bound }
        let status = elements.first {
            $0.type == "Status" && $0.props["label"]?.string?.lowercased() != "freshness"
        }
        return status.flatMap { resolvedWebLeafDefinition($0.props, state: state)["message"]?.string }
    }
}
