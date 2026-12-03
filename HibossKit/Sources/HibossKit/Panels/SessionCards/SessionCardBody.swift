// The body of a card per shape and density, plus the small parts the bodies share:
// the row bar, count chips and fixed-height item rows. Every row is a slot of fixed height.
// Exports: SessionCardBody (internal). Dependencies: SwiftUI, the digests, PanelMiniChartView.

import SwiftUI

struct SessionCardBody: View {
    let digest: SessionCardDigest
    let density: SessionCardDensity
    /// An attention row sits above: the body gives up its lowest-priority band.
    let attention: Bool
    let palette: SessionCardPalette
    let scale: CGFloat
    let fallback: PanelMiniChart?
    let onAction: (SessionCardAction) -> Void

    var body: some View {
        switch digest {
        case let .checklist(list):
            ChecklistCardBody(list: list, density: density, attention: attention, parts: parts, onAction: onAction)
        case let .testSuite(suite):
            TestSuiteCardBody(suite: suite, density: density, attention: attention, parts: parts)
        case let .progress(progress):
            ProgressCardBody(progress: progress, density: density, attention: attention, parts: parts)
        case let .series(series):
            SeriesCardBody(series: series, density: density, attention: attention, parts: parts)
        case let .monitor(monitor):
            MonitorCardBody(monitor: monitor, density: density, attention: attention, parts: parts)
        case let .other(other):
            OtherCardBody(other: other, density: density, attention: attention, parts: parts)
        }
    }

    private var parts: CardParts { CardParts(palette: palette, scale: scale, fallback: fallback) }
}

/// Shared building blocks, all scaled by the card's text-size factor.
@MainActor
struct CardParts {
    let palette: SessionCardPalette
    let scale: CGFloat
    var fallback: PanelMiniChart? = nil
    var rowHeight: CGFloat { 15 * scale }
    var noteHeight: CGFloat { 13 * scale }
    var spacing: CGFloat { 4 * scale }

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size * scale, weight: weight) }

    /// A big number and what it counts: "21 of 31 done", "68% 6.8 GiB".
    func summary(_ value: String, _ detail: String, strip: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5 * scale) {
            NumericText(text: value, font: font(strip ? 17 : 20, .semibold), color: palette.ink)
            Text(verbatim: detail).font(font(12)).foregroundStyle(palette.secondary).lineLimit(1)
        }
        .frame(height: (strip ? 21 : 24) * scale, alignment: .bottomLeading)
    }

    /// One segment per row in row order, on an idle track so an empty table still draws the bar.
    func rowBar(_ rows: [PanelRowStatus]) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(palette.idle.opacity(0.5))
            if !rows.isEmpty { PanelMiniChartView(chart: .rows(rows), tint: palette.live, palette: palette.rows) }
        }
        .frame(height: 7 * scale)
        .clipShape(RoundedRectangle(cornerRadius: 2 * scale))
        .accessibilityHidden(true)
    }

    func chip(_ glyph: String, _ text: String, _ color: Color, emphasised: Bool = false) -> some View {
        HStack(spacing: 3 * scale) {
            Image(systemName: glyph).font(font(9, .bold)).foregroundStyle(color)
            Text(verbatim: text).font(font(11.5, emphasised ? .semibold : .regular))
                .foregroundStyle(emphasised ? color : palette.secondary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    /// A fixed-height item row: glyph, one-line title, optional trailing detail and note line.
    func itemRow(glyph: String, color: Color, title: String, detail: String? = nil, note: String? = nil,
                 bold: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 7 * scale) {
            Image(systemName: glyph).font(font(10, .bold)).foregroundStyle(color)
                .frame(width: 14 * scale, height: rowHeight)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title).font(font(12, bold ? .semibold : .regular)).foregroundStyle(palette.ink)
                    .lineLimit(1).frame(height: rowHeight)
                if let note {
                    Text(verbatim: note).font(font(11)).foregroundStyle(palette.secondary)
                        .lineLimit(1).frame(height: noteHeight)
                }
            }
            Spacer(minLength: 4 * scale)
            if let detail {
                Text(verbatim: detail).font(font(11)).foregroundStyle(palette.tertiary).lineLimit(1)
                    .frame(height: rowHeight)
            }
        }
    }

    /// A placeholder row: a dash in a slot that has no data, so the slot never collapses.
    var emptyRow: some View {
        Text(verbatim: "—").font(font(12)).foregroundStyle(palette.tertiary)
            .frame(height: rowHeight).padding(.leading, 21 * scale)
    }

    func caption(_ text: String) -> some View {
        Text(verbatim: text).font(font(11)).foregroundStyle(palette.tertiary).lineLimit(1)
            .frame(height: 14 * scale, alignment: .leading)
    }

    func chart(_ series: CardSeriesReading?, height: CGFloat, fallbackIfEmpty: Bool = true) -> some View {
        Group {
            if let series, series.values.contains(where: { $0 != nil }) {
                PanelMiniChartView(chart: .series(series.values, isBar: series.isBar), tint: palette.live,
                                   palette: palette.rows)
            } else if fallbackIfEmpty, let fallback {
                PanelMiniChartView(chart: fallback, tint: palette.live, palette: palette.rows)
            } else {
                Rectangle().fill(palette.hairline).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(height: height * scale)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// A value that rolls when it changes, unless Reduce Motion is on.
struct NumericText: View {
    let text: String
    let font: Font
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(verbatim: text)
            .font(font.monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .default, value: text)
    }
}
