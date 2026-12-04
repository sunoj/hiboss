// The bottom bar of a bot channel, in place of a composer: "Notify: Alerts only ⌄ · Bots can't
// read replies". The menu reads and writes the boss's per-channel level; a failed change (or a refused
// Handled mark) reverts and shows an inline error. Exports BotChannelBar. Dependencies: SwiftUI, BotChannelModel, Theme.

import HibossKit
import SwiftUI

struct BotChannelBar: View {
    @ObservedObject var model: BotChannelModel
    let onSelect: (ChannelNotifyLevel) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.channelAlerts) private var alerts

    private var level: ChannelNotifyLevel { model.notify ?? .default }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if let error = model.notifyError ?? alerts?.writeError {
                Text(verbatim: error).font(.footnote).foregroundStyle(Theme.negative)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("bot-notify-error")
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xxs) { menu; note }
            } else {
                HStack(spacing: Space.xs) {
                    menu
                    Text(verbatim: "·").foregroundStyle(Theme.ink3).accessibilityHidden(true)
                    note
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 0.5) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bot-channel-bar")
    }

    private var menu: some View {
        Menu {
            Picker(selection: Binding(get: { level }, set: onSelect)) {
                ForEach(ChannelNotifyLevel.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            } label: {
                Text("Notify")
            }
        } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: level == .off ? "bell.slash" : "bell").accessibilityHidden(true)
                Text("Notify: \(level.title)").lineLimit(1)
                ZStack {
                    if model.savingNotify {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                }
                .frame(width: 14)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .frame(minHeight: ControlMetric.minTap)
            .contentShape(Rectangle())
        }
        .disabled(model.savingNotify)
        .accessibilityLabel(Text("Notifications"))
        .accessibilityValue(Text(verbatim: level.title))
        .accessibilityIdentifier("bot-notify-menu")
    }

    private var note: some View {
        Text("Bots can't read replies").font(.footnote).foregroundStyle(Theme.ink2).lineLimit(2)
    }
}
