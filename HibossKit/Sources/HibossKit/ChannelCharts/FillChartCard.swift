// The loaded fill chart card: hero 24 h net, fill counts, the cumulative net line, hourly bars and
// the provider table, in compact (iPhone) or wide (Mac, iPad) layouts, plus the one-line quiet state.
// VoiceOver reads one summary and reaches the hourly values through an AXChartDescriptor.
// Exports internal FillChartCard. Dependencies: SwiftUI, Charts, FillChart, BotChannelPalette.

import Charts
import SwiftUI

struct FillChartCard: View {
    let chart: FillChart
    let style: FillChartStyle
    let palette: BotChannelPalette
    let isCollapsed: Binding<Bool>?
    let now: Date

    private var collapsed: Bool { style == .compact && isCollapsed?.wrappedValue == true }

    var body: some View {
        FillChartCardFrame(palette: palette) {
            if chart.isQuiet {
                quiet
            } else if style == .wide {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) { label; hero; providers }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) { charts }.frame(maxWidth: 430)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    label
                    hero
                    if !collapsed {
                        charts
                        providers
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(FillChartDescriptor(chart: chart))
        .accessibilityActions {
            if style == .compact, let isCollapsed {
                Button(isCollapsed.wrappedValue ? kitL("Show chart") : kitL("Hide chart")) {
                    isCollapsed.wrappedValue.toggle()
                }
            }
        }
    }

    private var summary: String {
        guard !chart.isQuiet else { return quietLine }
        let fills = kitL("\(chart.fills) fills")
        return kitL("Fills, last 24 hours: \(fills), reported net \(money(chart.netUnits))")
    }

    private var quietLine: String {
        guard let last = chart.lastFillAt else { return kitL("No fills in 24 hours") }
        return kitL("No fills in 24 hours · last fill \(Self.relative(last, now: now))")
    }

    static func relative(_ date: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(for: date, relativeTo: now)
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: quietLine).font(.subheadline).foregroundStyle(palette.secondary)
            bars.frame(height: 10)
        }
    }

    private var label: some View {
        HStack {
            Text(kitL("Fills · last 24 h UTC")).font(.caption.weight(.semibold)).foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
            if style == .compact, let isCollapsed {
                Button { isCollapsed.wrappedValue.toggle() } label: {
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isCollapsed.wrappedValue ? 0 : 180))
                }
                .buttonStyle(.borderless).foregroundStyle(palette.tertiary)
                .accessibilityIdentifier("fill-chart-collapse")
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: money(chart.netUnits))
                .font(style == .wide ? .largeTitle.weight(.semibold) : .title.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(chart.netUnits > 0 ? palette.settled : .primary)
            HStack(spacing: 6) {
                Text(kitL("\(chart.fills) fills"))
                if chart.unpriced > 0 {
                    Text(verbatim: "·").accessibilityHidden(true)
                    Text(kitL("\(chart.unpriced) unpriced"))
                }
            }
            .font(.subheadline).monospacedDigit().foregroundStyle(palette.secondary)
        }
    }

    @ViewBuilder private var charts: some View {
        if style == .wide { caption(kitL("Cumulative net")) }
        if chart.priced > 0 {
            Chart(Array(chart.cumulative.enumerated()), id: \.offset) { point in
                LineMark(x: .value(kitL("Hour"), point.offset), y: .value(kitL("Net"), point.element))
                    .lineStyle(StrokeStyle(lineWidth: 2)).foregroundStyle(palette.live)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).chartXScale(domain: 0...max(1, chart.buckets.count - 1))
            .frame(height: 44)
        }
        if style == .wide { caption(kitL("Fills per hour")) }
        bars.frame(height: 44)
        axis
    }

    /// One bar per hour; empty hours draw a hairline stub so the day still reads as 24 slots.
    private var bars: some View {
        let peak = max(1, chart.buckets.map(\.fills).max() ?? 1)
        let stub = Double(peak) * 0.08
        return Chart(chart.buckets) { bucket in
            BarMark(x: .value(kitL("Hour"), bucket.hour), y: .value(kitL("Fills"), bucket.fills == 0 ? stub : Double(bucket.fills)))
                .foregroundStyle(bucket.fills == 0 ? palette.hairline : palette.live)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: 0...Double(peak))
    }

    private var axis: some View {
        let marks = style == .wide ? [0, 6, 12, 18] : [0, 12]
        return HStack {
            ForEach(marks, id: \.self) { index in
                Text(verbatim: hourLabel(index)).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(kitL("now")).frame(alignment: .trailing)
        }
        .font(.caption2).monospacedDigit().foregroundStyle(palette.tertiary)
    }

    private func hourLabel(_ index: Int) -> String {
        guard chart.buckets.indices.contains(index) else { return "" }
        return "\(chart.buckets[index].hour.suffix(2)):00"
    }

    @ViewBuilder private var providers: some View {
        if !chart.providers.isEmpty {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(chart.providers) { row in
                    GridRow {
                        BotChip(text: row.provider, tag: false, palette: palette, small: true)
                        Text(kitL("\(row.fills) fills")).foregroundStyle(palette.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(verbatim: row.priced == 0 ? "—" : money(row.netUnits))
                            .foregroundStyle(row.netUnits > 0 && row.priced > 0 ? palette.settled : .primary)
                            .gridColumnAlignment(.trailing)
                    }
                    .font(.footnote).monospacedDigit()
                }
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(.caption).foregroundStyle(palette.tertiary)
    }

    private func money(_ units: Int64) -> String { BotFormat.money(units: units) }
}

/// "Hourly values" for VoiceOver's audio graph and chart rotor: fills per UTC hour.
struct FillChartDescriptor: AXChartDescriptorRepresentable {
    let chart: FillChart

    func makeChartDescriptor() -> AXChartDescriptor {
        let hours = chart.buckets.map { "\($0.hour.suffix(2)):00 UTC" }
        let peak = Double(max(1, chart.buckets.map(\.fills).max() ?? 1))
        let x = AXCategoricalDataAxisDescriptor(title: kitL("Hour"), categoryOrder: hours)
        let y = AXNumericDataAxisDescriptor(title: kitL("Fills"), range: 0...peak, gridlinePositions: []) {
            kitL("\(Int($0)) fills")
        }
        let points = zip(hours, chart.buckets).map { AXDataPoint(x: $0, y: Double($1.fills)) }
        let series = AXDataSeriesDescriptor(name: kitL("Hourly values"), isContinuous: false, dataPoints: points)
        return AXChartDescriptor(title: kitL("Fills, last 24 hours"), summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}
