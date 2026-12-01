// The tracked-event preview drawn the way the channel will draw it: the chart header (hero, caption,
// count) and the grouped row "3 × Deploys" with the chosen columns, inside a dashed border so it
// never reads as live data. One accessibility element labelled "Preview". The row area keeps the
// height of three lines, so editing never makes the form below it jump.
// Exports TemplatePreviewView. Dependencies: SwiftUI, TemplatePreview, BotChannelPalette, BotChip.

import SwiftUI

public struct TemplatePreviewView: View {
    private let preview: TemplatePreview
    private let palette: BotChannelPalette
    private let footnote: String?

    public init(_ preview: TemplatePreview, palette: BotChannelPalette, footnote: String? = nil) {
        self.preview = preview
        self.palette = palette
        self.footnote = footnote
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kitL("Preview")).font(.caption.weight(.semibold)).foregroundStyle(palette.secondary)
                .textCase(.uppercase)
            header
            group
            if let footnote {
                Text(verbatim: footnote).font(.caption).foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.live.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: preview.accessibilityLabel))
        .accessibilityIdentifier("template-preview")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: preview.hero).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1)
                Text(verbatim: preview.caption).font(.caption).foregroundStyle(palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(verbatim: preview.count).font(.subheadline.weight(.semibold)).foregroundStyle(palette.secondary)
                .monospacedDigit().lineLimit(1)
        }
    }

    private var group: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.settled).frame(width: 16)
                Text(verbatim: preview.title).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                if let total = preview.total {
                    Text(verbatim: total).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(preview.rows) { row in line(row) }
                if preview.rows.isEmpty {
                    Text(kitL("No recent message matches yet.")).font(.subheadline).foregroundStyle(palette.tertiary)
                        .padding(.vertical, 5)
                }
            }
            .padding(.leading, 24)
            .frame(minHeight: 84, alignment: .top)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(palette.surface)
        .overlay(alignment: .leading) { Rectangle().fill(palette.settled).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func line(_ row: TemplatePreview.Row) -> some View {
        let shown = row.columns.filter { !$0.value.isEmpty }
        return HStack(spacing: 8) {
            ForEach(Array(shown.filter { !$0.isNumber }.enumerated()), id: \.offset) { index, column in
                if column.value == row.tag {
                    BotChip(text: column.value, tag: true, palette: palette, small: true).lineLimit(1)
                } else {
                    Text(verbatim: column.value).font(.subheadline).lineLimit(1)
                        .foregroundStyle(index == 0 ? Color.primary : palette.secondary)
                }
            }
            Spacer(minLength: 4)
            ForEach(Array(shown.filter(\.isNumber).enumerated()), id: \.offset) { _, column in
                Text(verbatim: column.value).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
            }
            if let time = row.time {
                Text(verbatim: BotFormat.time(time)).font(.caption).foregroundStyle(palette.tertiary)
                    .monospacedDigit().lineLimit(1).fixedSize()
            }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
    }
}
