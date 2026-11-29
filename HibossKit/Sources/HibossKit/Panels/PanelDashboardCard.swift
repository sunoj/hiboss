// Shared dashboard tile with native activation, attribution, and freshness.
// Exports: PanelDashboardCard and PanelFreshnessLabel for macOS and iOS panels.
// Dependencies: SwiftUI, PanelTilePreview, and PanelFreshnessPhrase.

import SwiftUI

public struct PanelDashboardCard: View {
    let tile: PanelTile
    let freshness: () -> PanelFreshnessPhrase
    let pendingCount: Int
    let clock: () -> Date
    let open: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    public init(tile: PanelTile, freshness: @autoclosure @escaping () -> PanelFreshnessPhrase, pendingCount: Int, clock: @escaping () -> Date = { .now }, open: @escaping () -> Void) {
        self.tile = tile
        self.freshness = freshness
        self.pendingCount = pendingCount
        self.clock = clock
        self.open = open
    }

    public var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: tile.fixture.title).font(.headline).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if tile.preference.placement == .pinned { Image(systemName: "pin.fill").foregroundStyle(.secondary) }
                    if tile.lifecycle.taskState.isEnded, tile.preference.seenTerminalVersion != tile.metadata?.metadataVersion {
                        Circle().fill(.blue).frame(width: 7, height: 7).accessibilityLabel(kitL("Unread result"))
                    }
                    Image(systemName: "chevron.right.circle.fill")
                        .font(.title3).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                if pendingCount > 0 {
                    Label(kitL("Needs input · \(pendingCount)"), systemImage: "text.bubble.fill")
                        .font(.callout.weight(.semibold)).foregroundStyle(.orange)
                }
                PanelTilePreview(tile: tile).equatable()
                    .saturation(tile.lifecycle.taskState == .lost ? 0 : 1)
                footer
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.5 : hovering ? 0.2 : 0), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tile.fixture.title)
        .accessibilityHint(kitL("Open panel details"))
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(verbatim: tile.sourceLabel).lineLimit(1)
                Spacer(minLength: 0)
                freshnessLabel
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: tile.sourceLabel).lineLimit(1)
                freshnessLabel
            }
        }
        .font(.caption2).foregroundStyle(.secondary)
    }

    private var freshnessLabel: some View {
        PanelFreshnessLabel(freshness: freshness(), lostReason: tile.lifecycle.lostReason, clock: clock)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var surface: Color {
#if os(macOS)
        colorScheme == .dark ? Color(nsColor: .controlBackgroundColor) : Color.primary.opacity(0.045)
#else
        Color(uiColor: .secondarySystemGroupedBackground)
#endif
    }
}

public struct PanelFreshnessLabel: View {
    private let freshness: () -> PanelFreshnessPhrase
    private let lostReason: String?
    private let clock: () -> Date
    @Environment(\.surfaceIsVisible) private var isVisible

    public init(freshness: @autoclosure @escaping () -> PanelFreshnessPhrase, lostReason: String? = nil,
                clock: @escaping () -> Date = { .now }) {
        self.lostReason = lostReason
        self.clock = clock
        self.freshness = freshness
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1).paused(!isVisible)) { _ in
            let value = freshness()
            Label(value.text(at: clock(), lostReason: lostReason), systemImage: value.symbol).foregroundStyle(value.color)
        }
    }
}
