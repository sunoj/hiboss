// The bot channel's fixed header: bot glyph, channel name, a one-line caption and the Notify popup.
// A failed notify load or write replaces the caption in place, so nothing below moves.
// Exports BotChannelHeader and BotGlyph. Dependencies: SwiftUI, HibossKit, BotChannelModel, TodayStyle.

import HibossKit
import SwiftUI

struct BotChannelHeader: View {
    let title: String
    @ObservedObject var model: BotChannelModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            BotGlyph(size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.title3.weight(.semibold)).foregroundStyle(TodayStyle.ink)
                    .lineLimit(1).truncationMode(.tail).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                caption
            }
            Spacer(minLength: 12)
            notifyPicker
        }
        // Same column as the list below, so the header lines up at every window width.
        .frame(maxWidth: 900)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("bot-channel.header")
    }

    @ViewBuilder private var caption: some View {
        if let error = model.notify.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(TodayStyle.signal).lineLimit(1)
                .accessibilityIdentifier("bot-channel.notify-error")
        } else {
            Text(L("Bot channel · send-only"))
                .font(.caption).foregroundStyle(TodayStyle.secondary).lineLimit(1)
        }
    }

    private var notifyPicker: some View {
        Picker(L("Notify"), selection: Binding(
            get: { model.notify.level },
            set: { level in Task { await model.setNotify(level) } })) {
            ForEach(ChannelNotifyLevel.allCases, id: \.self) { level in
                Text(verbatim: level.title).tag(level)
            }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .disabled(!model.canChangeNotify)
        .help(L("Which events from this channel send a notification"))
        .accessibilityIdentifier("bot-channel.notify")
    }
}

/// The bot mark used for integration sessions in the header and the sidebar.
struct BotGlyph: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "dot.radiowaves.left.and.right")
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(TodayStyle.live)
            .frame(width: size, height: size)
            .background(TodayStyle.liveSoft, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.tile))
            .accessibilityLabel(L("Bot"))
    }
}
