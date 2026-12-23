// Two-line session row: "project / branch" with its time, then status · agent; a bot channel
// shows the bot's own avatar instead of a project tile and, while one is unhandled, its latest
// unhandled alert in place of the status (same line, so the row keeps its height).
// Exports: SessionRow and TodaySession localization for Activity.
// Dependencies: SwiftUI, HibossKit TodaySession and Theme.

import HibossKit
import SwiftUI

extension TodaySession {
    var localizedLabel: String {
        id == SessionGrouping.directSessionID ? String(localized: "Direct") : projectLabel
    }
}

struct SessionRow: View {
    let session: TodaySession
    let priority: MessagePriority?
    /// The open question; it says more than the agent's name when the session waits on the boss.
    var question: String?
    @Environment(\.projectSessions) private var inventory
    @Environment(\.agentAvatars) private var avatars
    @Environment(\.channelAlerts) private var channelAlerts

    private var identity: ProjectSession? { inventory.first { $0.id == session.id } }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var projectName: String { identity?.label ?? session.localizedLabel }

    /// The branch after the name; a default branch, or one the label already names, is not repeated.
    private var branchSuffix: String? {
        guard let branch = session.branch ?? identity?.branch, !branch.isEmpty,
              !projectName.contains(branch) else { return nil }
        return " / " + branch
    }

    /// The project stays whole; the branch, in secondary ink, is what truncates.
    private var title: Text {
        Text(verbatim: projectName) + Text(verbatim: branchSuffix ?? "").foregroundColor(Theme.ink3)
    }

    /// One line under the name: what the session is doing, then who is doing it.
    private var subtitle: String {
        [priority.map { String(localized: $0.localizedTitle) } ?? session.statusText,
         question ?? agentName ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: Space.s) {
            avatar
            VStack(alignment: .leading, spacing: Space.xxs) {
                if typeSize.isAccessibilitySize {
                    stackedTitle
                } else {
                    // One line: the branch truncates first so the time always fits.
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) { nameLine; timeText }
                }
                subtitleText.font(.subheadline).foregroundStyle(Theme.ink2)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
        }
        .padding(.vertical, Space.xxs)
        .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var agentName: String? { session.agentName ?? identity?.agentName }

    /// A bot channel's latest unhandled alert, once the handled state has loaded.
    private var unhandledAlert: String? {
        guard BotAvatar.isBot(agentName, avatars: avatars), let channelAlerts, channelAlerts.hasLoaded,
              let latest = channelAlerts.latestUnhandled(sessionID: session.id) else { return nil }
        let title = String(MessageMarkdown.inline(latest.title).characters)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private var subtitleText: Text {
        guard let alert = unhandledAlert else { return Text(verbatim: subtitle) }
        let warning = Text(Image(systemName: "exclamationmark.triangle.fill")) + Text(verbatim: " " + alert)
        return warning.foregroundColor(Theme.warn) + Text(verbatim: agentName.map { " · " + $0 } ?? "")
    }

    /// The project tile (a bot channel: the bot's own avatar) with the session's state as a corner badge.
    private var avatar: some View {
        Group {
            if BotAvatar.isBot(agentName, avatars: avatars) {
                BotAvatar(agentName: agentName, size: AvatarSize.row)
            } else {
                ProjectAvatarView(project: identity?.avatarProject
                    ?? ProjectIdentity(id: session.id, slug: session.projectLabel, displayName: projectName),
                    size: AvatarSize.row)
            }
        }
            .overlay(alignment: .bottomTrailing) {
                // A fixed size: the badge's ring does not grow with Dynamic Type, so neither does it.
                statusMark.font(.system(size: 10, weight: .bold))
                    .frame(width: 16, height: 16)
                    .background(Theme.surface, in: Circle())
                    .offset(x: 4, y: 4)
            }
            .padding(.trailing, 4)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var statusMark: some View {
        if let priority {
            Image(systemName: priority == .critical ? "exclamationmark.octagon" : "exclamationmark.circle")
                .foregroundStyle(priority.textColor)
        } else if session.hasLiveWork(now: .now) {
            Circle().fill(Theme.live).frame(width: 8, height: 8)
        } else {
            Image(systemName: session.status == "ended" ? "stop.circle" : "circle").foregroundStyle(Theme.ink3)
        }
    }

    private var stackedTitle: some View {
        VStack(alignment: .leading, spacing: Space.xxs) { nameLine; timeText }
    }

    private var nameLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            title.font(.headline)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            Spacer(minLength: Space.xxs)
            SessionReadIndicator(sessionID: session.id, needsYou: session.needsYou)
        }
    }

    @ViewBuilder private var timeText: some View {
        if let date = session.lastActivityDate {
            RecordedTimeText(date: date).font(.caption).foregroundStyle(Theme.ink3).fixedSize()
        }
    }
}
