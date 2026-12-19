// Shows option media in an ordered two-up comparison with full-screen zoom.
// Exports: OptionMediaComparison used by pending and resolved decision surfaces.
// Dependencies: SwiftUI, HibossKit OptionMedia, DecisionSettlement and semantic theme colours.

import HibossKit
import SwiftUI

struct OptionMediaComparison: View {
    let options: [String]
    let media: [OptionMedia]
    var metadata: MessageMetadata? = nil
    var settlement: DecisionSettlement? = nil
    var compact = false
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var selectedMedia: MediaSession?

    private var orderedMedia: [OptionMedia] {
        options.compactMap { option in
            let normalizedOption = option.trimmingCharacters(in: .whitespacesAndNewlines)
            return media.first {
                $0.label.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedOption
            }
        }
    }

    @ViewBuilder
    var body: some View {
        let ordered = orderedMedia
        let columns = textSize.isAccessibilitySize ? 1 : 2
        if !ordered.isEmpty {
            Grid(alignment: .topLeading, horizontalSpacing: Space.xs, verticalSpacing: Space.s) {
                ForEach(Array(stride(from: 0, to: ordered.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(ordered[start..<min(start + columns, ordered.count)]) { media in
                            OptionMediaTile(media: media,
                                            description: metadata?.optionDescription(for: media.label),
                                            settlement: selection(for: media), compact: compact) { open(media) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .closesOnRouteTakeover { selectedMedia = nil }
            .fullScreenCover(item: $selectedMedia) { session in
                MediaViewer(items: session.items, startIndex: session.index)
            }
        }
    }

    private func open(_ tapped: OptionMedia) {
        let items = orderedMedia.compactMap { option -> MediaItem? in
            guard let url = URL(string: option.url) else { return nil }
            let preview = option.displayURL == option.url ? nil : URL(string: option.displayURL)
            return MediaItem(url: url, kind: .image, previewURL: preview, title: option.label,
                             caption: option.caption)
        }
        guard let index = items.firstIndex(where: { $0.title == tapped.label }) else { return }
        selectedMedia = MediaSession(items: items, index: index)
    }

    private func selection(for media: OptionMedia) -> DecisionSettlement? {
        guard let settlement, settlement.dismissed == nil,
              media.label.trimmingCharacters(in: .whitespacesAndNewlines)
                == settlement.answer.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return settlement
    }
}

private struct OptionMediaTile: View {
    let media: OptionMedia
    let description: String?
    let settlement: DecisionSettlement?
    let compact: Bool
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if !compact {
                Text(verbatim: media.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                OptionDescriptionText(text: description)
            }
            preview
                .overlay {
                    Button(action: open) { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(String(localized: "Open image for \(media.label)"))
                        .accessibilityLabel(Text("Open image for \(media.label)")
                            + Text(verbatim: description.map { ". \($0)" } ?? ""))
                        .accessibilityValue(Text(verbatim: selectionValue))
                }
                .overlay { thumbnail }
                .overlay(alignment: .bottomLeading) {
                    if compact { thumbnailLabel }
                }
                .background(Theme.surface2)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .frame(minWidth: ControlMetric.minTap, minHeight: ControlMetric.minTap)
            if let settlement {
                Label { Text(verbatim: selectionValue) } icon: { Image(systemName: settlement.symbol) }
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !compact, let caption = media.caption, !caption.isEmpty {
                Text(verbatim: caption)
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var thumbnailLabel: some View {
        Text(verbatim: media.label)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            .padding(4)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    @ViewBuilder private var preview: some View {
        let surface = Rectangle().fill(Theme.surface2)
        if compact {
            surface.frame(height: ControlMetric.minTap)
        } else {
            surface.aspectRatio(1.35, contentMode: .fit)
        }
    }

    private var selectionValue: String {
        guard let settlement else { return "" }
        return settlement.isAutoDefault ? String(localized: "Auto-selected") : String(localized: "Selected")
    }

    private var thumbnail: some View {
        RemoteImage(url: URL(string: media.displayURL), compact: true,
                    retryIdentifier: "option-media-retry-\(media.label)") { image in
                image.resizable().scaledToFill()
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("option-media-image-\(media.label)")
        }
    }
}
