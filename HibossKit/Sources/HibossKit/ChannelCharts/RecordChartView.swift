// The record chart cards at the top of a bot channel, shared by iOS and macOS: one card per active
// template that has ever had a record, in the server's order. Nothing while loading, nothing for a
// channel without templates, one in-card error with Retry. On iPhone the first card is open and the
// rest fold to one line unless the boss chose otherwise; a template filter shows only its card, open.
// Exports RecordChartView and RecordChartStyle. Dependencies: SwiftUI, RecordChart, RecordChartCard.

import SwiftUI

/// Compact: iPhone (foldable, charts under the numbers). Wide: Mac and iPad (numbers left, charts right).
public enum RecordChartStyle: Sendable {
    case compact, wide
}

public struct RecordChartView: View {
    private let state: RecordChartLoadState
    private let style: RecordChartStyle
    private let palette: BotChannelPalette?
    private let folds: Binding<[String: Bool]>?
    private let focus: String?
    private let now: Date?
    private let onRetry: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    /// `folds` holds the boss's explicit folded/open choice per template id (compact only); a
    /// template without one is open when it is first. `focus` is the selected template filter.
    /// `now` fixes the "last … ago" reference (tests).
    public init(state: RecordChartLoadState, style: RecordChartStyle = .compact, palette: BotChannelPalette? = nil,
                folds: Binding<[String: Bool]>? = nil, focus: String? = nil, now: Date? = nil,
                onRetry: @escaping () -> Void) {
        self.state = state
        self.style = style
        self.palette = palette
        self.folds = folds
        self.focus = focus
        self.now = now
        self.onRetry = onRetry
    }

    public var body: some View {
        let palette = palette ?? .standard(for: colorScheme)
        switch state {
        case .loading:
            EmptyView()
        case .failed:
            RecordChartCardFrame(palette: palette) {
                HStack(spacing: 6) {
                    Text(kitL("Couldn't load charts")).font(.subheadline).foregroundStyle(palette.secondary)
                    Text(verbatim: "·").foregroundStyle(palette.tertiary).accessibilityHidden(true)
                    Button(kitL("Retry"), action: onRetry).font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.live).buttonStyle(.plain)
                        .accessibilityIdentifier("record-chart-retry")
                    Spacer(minLength: 0)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("record-chart-card")
        case .loaded:
            let charts = Array(state.visibleCharts.enumerated())
                .filter { focus == nil || $0.element.templateID == focus }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(charts, id: \.element.id) { index, chart in
                    RecordChartCard(chart: chart, style: style, palette: palette,
                                    isCollapsed: focus == nil ? fold(chart.templateID, first: index == 0) : nil,
                                    now: now ?? .now)
                }
            }
        }
    }

    private func fold(_ templateID: String, first: Bool) -> Binding<Bool>? {
        guard style == .compact, let folds else { return nil }
        return Binding(get: { folds.wrappedValue[templateID] ?? !first },
                       set: { folds.wrappedValue[templateID] = $0 })
    }
}

/// The card surface every record chart state shares.
struct RecordChartCardFrame<Content: View>: View {
    let palette: BotChannelPalette
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
