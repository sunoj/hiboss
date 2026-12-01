// One loaded record chart card: "<Name> · last 24 h UTC", the hero (24 h total in the template's
// unit, or the count for a count-only template), the running total, events per hour and the
// series table, compact (iPhone) or wide (Mac, iPad); a folded card is one line, a quiet one too.
// VoiceOver reads one summary and reaches the hourly counts through an AXChartDescriptor.
// Exports internal RecordChartCard. Dependencies: SwiftUI, RecordChart, RecordChartMarks, palette.

import SwiftUI

struct RecordChartCard: View {
    let chart: RecordChart
    let style: RecordChartStyle
    let palette: BotChannelPalette
    let isCollapsed: Binding<Bool>?
    let now: Date

    private var collapsed: Bool { style == .compact && isCollapsed?.wrappedValue == true }
    private var marks: RecordChartMarks { RecordChartMarks(chart: chart, style: style, palette: palette) }

    var body: some View {
        RecordChartCardFrame(palette: palette) {
            if chart.isQuiet {
                quiet
            } else if collapsed {
                label
            } else if style == .wide {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) { label; hero; marks.seriesTable }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) { marks }.frame(maxWidth: 430)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) { label; hero; marks; marks.seriesTable }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(RecordChartDescriptor(chart: chart))
        .accessibilityActions {
            if style == .compact, let isCollapsed {
                Button(isCollapsed.wrappedValue ? kitL("Show chart") : kitL("Hide chart")) {
                    isCollapsed.wrappedValue.toggle()
                }
            }
        }
        .accessibilityIdentifier("record-chart-card")
    }

    private var countPhrase: String { RecordFormat.count(chart.events, chart.name) }

    private var summary: String {
        guard !chart.isQuiet else { return quietLine }
        guard chart.hasValue else { return kitL("\(chart.name), last 24 hours: \(countPhrase)") }
        return kitL("\(chart.name), last 24 hours: \(countPhrase), total \(chart.format(units: chart.valueUnits))")
    }

    private var quietLine: String {
        guard let last = chart.lastRecordAt else { return kitL("\(chart.name): none in 24 hours") }
        return kitL("\(chart.name): none in 24 hours · last \(Self.relative(last, now: now))")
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
            marks.bars.frame(height: 10)
        }
    }

    /// The title row; folded, it also carries the 24 h count. The chevron folds and opens (iPhone).
    private var label: some View {
        HStack(spacing: 8) {
            Text(kitL("\(chart.name) · last 24 h UTC")).font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if collapsed {
                Text(verbatim: chart.events.formatted()).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            if style == .compact, let isCollapsed {
                Button { isCollapsed.wrappedValue.toggle() } label: {
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isCollapsed.wrappedValue ? 0 : 180))
                }
                .buttonStyle(.borderless).foregroundStyle(palette.tertiary)
                .accessibilityIdentifier("record-chart-collapse")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if collapsed { isCollapsed?.wrappedValue = false } }
    }

    private var hero: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: chart.hasValue ? chart.format(units: chart.valueUnits) : chart.events.formatted())
                    .font(style == .wide ? .largeTitle.weight(.semibold) : .title.weight(.semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(verbatim: chart.hasValue ? kitL("Total") : chart.name)
                    .font(.subheadline).foregroundStyle(palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: chart.hasValue ? countPhrase : kitL("counts only"))
                if chart.hasValue, chart.valued < chart.events {
                    Text(kitL("\(chart.events - chart.valued) without an amount")).foregroundStyle(palette.tertiary)
                }
            }
            .font(.subheadline).monospacedDigit().foregroundStyle(palette.secondary).lineLimit(1)
        }
    }
}
