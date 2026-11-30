// The fills header card shared by iOS and macOS: loads itself from the API, or draws a state the
// screen loaded. A channel that never had a fill draws nothing; a quiet one draws one line; a load
// error stays inside the card with Retry. Exports FillChartView and FillChartStyle.
// Dependencies: SwiftUI, FillChart, FillChartCard, BotChannelPalette.

import SwiftUI

/// Compact: iPhone (collapsible, charts under the numbers). Wide: Mac and iPad (numbers left, charts right).
public enum FillChartStyle: Sendable {
    case compact, wide
}

public struct FillChartView: View {
    private enum Source {
        case api(HibossAPI, sessionID: String, revision: String)
        case state(FillChartLoadState, onRetry: () -> Void)
    }

    private let source: Source
    private let style: FillChartStyle
    private let palette: BotChannelPalette?
    private let isCollapsed: Binding<Bool>?
    private let now: Date?
    @Environment(\.colorScheme) private var colorScheme
    @State private var loaded: FillChartLoadState = .loading
    @State private var attempt = 0

    /// Loads the chart and reloads whenever `revision` changes (the newest message id).
    public init(api: HibossAPI, sessionID: String, revision: String, style: FillChartStyle = .compact,
                palette: BotChannelPalette? = nil, isCollapsed: Binding<Bool>? = nil) {
        source = .api(api, sessionID: sessionID, revision: revision)
        self.style = style
        self.palette = palette
        self.isCollapsed = isCollapsed
        now = nil
    }

    /// Draws a chart the screen loaded itself. `now` fixes the "last fill … ago" reference (tests).
    public init(state: FillChartLoadState, style: FillChartStyle = .compact, palette: BotChannelPalette? = nil,
                isCollapsed: Binding<Bool>? = nil, now: Date? = nil, onRetry: @escaping () -> Void) {
        source = .state(state, onRetry: onRetry)
        self.style = style
        self.palette = palette
        self.isCollapsed = isCollapsed
        self.now = now
    }

    public var body: some View {
        switch source {
        case let .state(state, onRetry):
            content(state, onRetry: onRetry)
        case let .api(api, sessionID, revision):
            content(loaded) { attempt += 1 }
                .task(id: "\(sessionID)/\(revision)/\(attempt)") {
                    do {
                        let chart = try await api.fillChart(sessionID: sessionID)
                        guard !Task.isCancelled else { return }
                        loaded = .loaded(chart)
                    } catch {
                        if !Task.isCancelled { loaded = .failed }
                    }
                }
        }
    }

    @ViewBuilder private func content(_ state: FillChartLoadState, onRetry: @escaping () -> Void) -> some View {
        let palette = palette ?? .standard(for: colorScheme)
        switch state {
        case .loading:
            EmptyView()
        case .failed:
            FillChartCardFrame(palette: palette) {
                HStack(spacing: 6) {
                    Text(kitL("Couldn't load fills")).font(.subheadline).foregroundStyle(palette.secondary)
                    Text(verbatim: "·").foregroundStyle(palette.tertiary).accessibilityHidden(true)
                    Button(kitL("Retry"), action: onRetry).font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.live).buttonStyle(.borderless)
                        .accessibilityIdentifier("fill-chart-retry")
                    Spacer(minLength: 0)
                }
            }
        case let .loaded(chart) where chart.showsCard:
            FillChartCard(chart: chart, style: style, palette: palette, isCollapsed: isCollapsed, now: now ?? .now)
        case .loaded:
            EmptyView()
        }
    }
}

/// The card surface every fill chart state shares.
struct FillChartCardFrame<Content: View>: View {
    let palette: BotChannelPalette
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityIdentifier("fill-chart-card")
    }
}
