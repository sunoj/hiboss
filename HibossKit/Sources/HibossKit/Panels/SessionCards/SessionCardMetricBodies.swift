// Progress, series, monitor and fallback card bodies. Only progress shows a percentage, and only
// because its spec authors a range; a monitor shows its stage and observed values, never a percent.
// Exports: ProgressCardBody, SeriesCardBody, MonitorCardBody, OtherCardBody (internal).
// Dependencies: SwiftUI, CardParts, the metric digests and PanelMiniChartView.

import SwiftUI

struct ProgressCardBody: View {
    let progress: ProgressDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            parts.summary(percent, detail, strip: density == .strip)
            if progress.fraction != nil { bar }
            else { parts.chart(progress.series, height: 26) }
            if !attention {
                if density == .column, progress.fraction != nil, progress.series != nil {
                    parts.chart(progress.series, height: 26, fallbackIfEmpty: false)
                }
                parts.caption(caption)
            }
        }
    }

    private var percent: String {
        progress.fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
    }

    private var detail: String {
        let metrics = progress.metrics.map { "\($0.label) \($0.text)" }.joined(separator: " · ")
        return metrics.isEmpty ? progress.label : metrics
    }

    private var caption: String {
        guard let series = progress.series else { return progress.label }
        return [series.label, series.latest].compactMap { $0 }.joined(separator: " · ")
    }

    private var bar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(parts.palette.idle.opacity(0.5))
                if let fraction = progress.fraction {
                    Capsule().fill(parts.palette.live).frame(width: proxy.size.width * fraction)
                }
            }
        }
        .frame(height: 7 * parts.scale)
        .accessibilityHidden(true)
    }
}

struct SeriesCardBody: View {
    let series: SeriesDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            parts.summary(series.headline?.text ?? "—", detail, strip: density == .strip)
            parts.chart(series.series, height: density == .column && !attention ? 40 : 26)
            if density == .column && !attention { parts.caption(series.series?.label ?? "") }
        }
    }

    /// "58.4 ms · Configurations tested 4 of 4": the other metrics, then the authored denominator.
    private var detail: String {
        let others = series.secondary.map(\.text)
        let count = series.denominator.map { "\($0.label) \($0.text)" }
        return (others + [count].compactMap { $0 }).joined(separator: " · ")
    }
}

struct MonitorCardBody: View {
    let monitor: MonitorDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            // An open question replaces the stage line (design §5).
            if !attention, monitor.stage != nil { stage }
            if monitor.metrics.isEmpty {
                parts.chart(monitor.series, height: 26)
            } else if density == .column {
                metrics
                parts.chart(monitor.series, height: 26)
                if !attention { parts.caption(caption) }
            } else {
                HStack(spacing: 12 * parts.scale) {
                    metric(monitor.metrics.first)
                    parts.chart(monitor.series, height: 26)
                }
            }
        }
    }

    private var stage: some View {
        Text(verbatim: monitor.stage ?? "—").font(parts.font(12)).foregroundStyle(parts.palette.secondary)
            .lineLimit(1).frame(height: 16 * parts.scale)
    }

    private var caption: String {
        guard let series = monitor.series else { return "" }
        return [series.label, series.latest].compactMap { $0 }.joined(separator: " · ")
    }

    /// Three slots, always: a missing metric is a dash, so the row never reflows.
    private var metrics: some View {
        HStack(alignment: .top, spacing: 6 * parts.scale) {
            ForEach(0..<3, id: \.self) { index in
                metric(index < monitor.metrics.count ? monitor.metrics[index] : nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 34 * parts.scale, alignment: .top)
    }

    private func metric(_ reading: CardMetricReading?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3 * parts.scale) {
                NumericText(text: reading?.value ?? "—", font: parts.font(16, .semibold), color: parts.palette.ink)
                if let unit = reading?.unit {
                    Text(verbatim: unit).font(parts.font(11)).foregroundStyle(parts.palette.secondary).lineLimit(1)
                }
            }
            Text(verbatim: reading?.label ?? "").font(parts.font(11)).foregroundStyle(parts.palette.tertiary)
                .lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct OtherCardBody: View {
    let other: OtherDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            if let headline = other.headline, headline != "—", !attention {
                parts.summary(headline, other.headlineLabel ?? "", strip: density == .strip)
            }
            if let chart = other.chart ?? parts.fallback {
                PanelMiniChartView(chart: chart, tint: parts.palette.live, palette: parts.palette.rows)
                    .frame(height: 26 * parts.scale)
            }
            if let caption = other.caption, !attention {
                Text(verbatim: caption).font(parts.font(12)).foregroundStyle(parts.palette.secondary)
                    .lineLimit(density == .column || other.headline == nil ? 2 : 1)
            }
        }
    }
}
