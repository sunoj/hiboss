// Box grid tiles with authenticated thumbnails and localized item metadata.
// Exports BoxTile and BoxThumbnail for the browser and collection covers.
// Dependencies: SwiftUI, HibossKit, BoxMediaStore and Theme.

import HibossKit
import SwiftUI

struct BoxTile: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let item: BoxItem
    @ObservedObject var media: BoxMediaStore
    var squarePreview = false

    var body: some View {
        Group {
            if squarePreview && !textSize.isAccessibilitySize {
                preview.clipShape(RoundedRectangle(cornerRadius: Radius.small))
            } else {
                captionedTile
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilitySummary))
    }

    private var captionedTile: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            preview
                .frame(maxWidth: .infinity)
                .frame(minHeight: AvatarSize.row * 2)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Radius.small))
                .accessibilityHidden(true)
            tileTitle.font(.subheadline.weight(.semibold))
            badge
            if let date = ISOTimestamp.date(from: item.createdAt) {
                RecordedTimeText(date: date) { time in
                    Text(verbatim: [time, item.project].compactMap { $0 }.joined(separator: " · "))
                }
                .font(.caption)
                .foregroundStyle(Theme.ink2)
                .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            } else if let project = item.project {
                Text(verbatim: project).font(.caption).foregroundStyle(Theme.ink2)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.medium))

    }

    private var title: String {
        item.boxTitle.split(whereSeparator: \.isNewline).first.map(String.init) ?? item.boxTitle
    }

    @ViewBuilder private var tileTitle: some View {
        if textSize.isAccessibilitySize {
            Text(verbatim: title).lineLimit(3)
        } else {
            Text(verbatim: title).lineLimit(2, reservesSpace: true)
        }
    }

    private var provenance: String {
        guard case let .agent(_, name) = item.author else { return String(localized: "You") }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return String(localized: "Added by \(name)")
        }
        return String(localized: "Added by an agent")
    }

    private var badge: some View {
        HStack(spacing: Space.xxs) {
            provenanceText
            if item.liked { Image(systemName: "heart.fill").font(.caption) }
        }
        .foregroundStyle(Theme.ink2)
    }

    private var cardAuthor: String {
        if case let .agent(_, name) = item.author,
           let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        return item.authorLabel
    }

    private var provenanceText: some View {
        Text(verbatim: cardAuthor)
            .font(.caption2.weight(.medium))
            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            .padding(.horizontal, Space.xxs)
            .padding(.vertical, Space.xxs)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Radius.small))
    }

    private var accessibilitySummary: String {
        [title, item.kindLabel, item.kind == .link ? item.summary : nil, item.sizeLabel,
         provenance, item.liked ? String(localized: "Liked") : nil, item.relativeTime, item.project]
            .compactMap { $0 }.formatted(.list(type: .and))
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .image, .video:
            if squarePreview {
                Color.clear.aspectRatio(1, contentMode: .fit)
                    .overlay { BoxThumbnail(item: item, media: media) }
                    .clipped()
            } else {
                BoxThumbnail(item: item, media: media).frame(height: AvatarSize.row * 2)
            }
        case .text:
            Text(verbatim: item.text ?? item.note ?? item.kindLabel)
                .font(.caption).foregroundStyle(Theme.ink2)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.xs)
        case .link:
            previewLabel(item.summary ?? item.kindLabel)
        case .file:
            let kind = item.fileExtension.isEmpty ? item.formatLabel : item.fileExtension
            previewLabel([kind, item.sizeLabel].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func previewLabel(_ value: String) -> some View {
        Label {
            Text(verbatim: value).lineLimit(textSize.isAccessibilitySize ? nil : 2)
        } icon: {
            Image(systemName: item.symbol)
        }
        .font(.caption)
        .foregroundStyle(Theme.ink2)
        .padding(Space.xs)
    }
}

struct BoxThumbnail: View {
    let item: BoxItem
    @ObservedObject var media: BoxMediaStore
    /// A collection cover cell is too short for a duration or a file extension under the symbol.
    var symbolOnly = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.surface2
                if let image = media.thumbnail(item.id) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else if item.hasMedia && (item.kind == .image || item.kind == .video) {
                    if media.thumbnailErrors[item.id] != nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warn)
                            .accessibilityLabel("Media unavailable")
                    } else {
                        CompactImageWait(onRetry: { Task { await media.retryThumbnail(item) } })
                    }
                } else {
                    VStack(spacing: Space.xxs) {
                        Image(systemName: item.symbol).font(symbolOnly ? .footnote : .title2)
                        if item.kind == .file && !symbolOnly {
                            Text(verbatim: item.fileExtension).font(.caption2).lineLimit(1)
                        }
                    }.foregroundStyle(Theme.ink2)
                }
                if item.kind == .video {
                    VStack {
                        Image(systemName: "play.circle.fill").font(symbolOnly ? .footnote : .title2)
                        if !symbolOnly, let duration = item.durationLabel {
                            Text(verbatim: duration).font(.caption)
                        }
                    }.padding(Space.xxs)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.small))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
        }
        .accessibilityHidden(media.thumbnailErrors[item.id] == nil)
        .task(id: "\(item.id)#\(media.thumbnailEpochs[item.id] ?? 0)") { await media.showThumbnail(item) }
    }
}

struct BoxSearchRow: View {
    let item: BoxItem
    let query: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            highlight(item.boxTitle).font(.headline).lineLimit(2)
            if let match = secondary {
                highlight(match).font(.subheadline).foregroundStyle(Theme.ink2).lineLimit(3)
            }
            Text(verbatim: item.metadata).font(.caption).foregroundStyle(Theme.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var secondary: String? {
        [item.note, item.url, item.project, item.provenanceLabel, item.tags.joined(separator: " ")]
            .compactMap { $0 }.first { $0 != item.boxTitle && $0.localizedCaseInsensitiveContains(query) }
    }

    private func highlight(_ source: String) -> Text {
        var value = AttributedString(source)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var start = value.startIndex
        while start < value.endIndex, let match = value[start...].range(of: query, options: options),
              !match.isEmpty {
            value[match].inlinePresentationIntent = .stronglyEmphasized
            value[match].underlineStyle = .single
            start = match.upperBound
        }
        return Text(value)
    }
}
