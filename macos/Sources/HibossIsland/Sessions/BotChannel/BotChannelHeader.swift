// The bot channel's fixed header: bot glyph, channel name, a one-line caption, "Mark all handled" while
// any alert is unhandled, the quiet hint chip for a waiting suggestion, the Tracked events popup and the
// Notify popup. The button and the chip sit in the spacer's room, so they appear and hide without moving
// the popups. A failed notify or handled write replaces the caption in place, so nothing below moves.
// Exports BotChannelHeader, BotAvatar and BotGlyph.
// Dependencies: SwiftUI, HibossKit, BotChannelModel, ChannelTemplatesStore, TrackedEvents controls, TodayStyle.

import HibossKit
import SwiftUI

struct BotChannelHeader: View {
    let title: String
    let agentName: String?
    @ObservedObject var model: BotChannelModel
    @ObservedObject var templates: ChannelTemplatesStore
    let onTrackedEvents: (TrackedEventsRequest) -> Void
    @Environment(\.channelAlerts) private var alerts

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            BotAvatar(agentName: agentName, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.title3.weight(.semibold)).foregroundStyle(TodayStyle.ink)
                    .lineLimit(1).truncationMode(.tail).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                caption
            }
            // The name truncates first; the controls keep their labels until it is down to this width.
            .frame(minWidth: 140, alignment: .leading)
            .layoutPriority(-1)
            Spacer(minLength: 12)
            if let alerts, alerts.hasUnhandled(sessionID: model.sessionID, events: model.timeline.events) {
                Button {
                    Task { await alerts.markAll(sessionID: model.sessionID) }
                } label: {
                    AdaptiveLabel(L("Mark all handled"), systemImage: "checkmark.circle")
                }
                .help(L("Mark every alert in this channel handled on all your devices"))
                .accessibilityIdentifier("bot-channel.mark-all-handled")
            }
            if let first = templates.waiting.first {
                TrackedEventsHintChip(waiting: templates.waiting,
                                      onReview: { onTrackedEvents(TrackedEventsRequest(path: [.template(first.id)])) },
                                      onDismiss: { templates.waiting.forEach(templates.dismissHint) })
            }
            if templates.isAvailable {
                TrackedEventsButton(templates: templates, events: model.chart.eventsByTemplate,
                                    onOpen: onTrackedEvents)
            }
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
        if let error = model.notify.error ?? alerts?.writeError {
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
/// The bot's own avatar when the server has one (a fixed avatar, or the sender's avatar_url it
/// cached); otherwise the bot glyph. Sidebar and header use it, so both match the message rows.
struct BotAvatar: View {
    let agentName: String?
    let size: CGFloat
    @Environment(\.agentAvatars) private var avatars

    var body: some View {
        if let agentName, avatars?.url(forName: agentName) != nil {
            AgentAvatarView(name: agentName, size: size)
        } else {
            BotGlyph(size: size)
        }
    }
}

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
