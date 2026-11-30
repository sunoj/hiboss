// The session screen's title button: avatar, "project / branch" and a chevron; it opens the details.
// A bot channel wears the bot's own avatar (BotAvatar) instead of the project tile.
// Exports SessionTitleButton. Dependencies: SwiftUI, ProjectAvatarView, BotAvatar, Theme.

import HibossKit
import SwiftUI

struct SessionTitleButton: View {
    let title: String
    let project: ProjectIdentity?
    /// A bot channel shows its sender's avatar, or the bot glyph while the sender is unknown.
    let isBot: Bool
    let agentName: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if isBot {
                    BotAvatar(agentName: agentName, size: AvatarSize.inline)
                } else if let project {
                    ProjectAvatarView(project: project, size: AvatarSize.inline)
                }
                Text(verbatim: title).font(.headline).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .foregroundStyle(Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("session-title")
    }
}
