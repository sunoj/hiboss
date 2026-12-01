// The mark of an integration (webhook bot) session in the session list and the bot screen header:
// the bot's own avatar from the agents list (a fixed avatar, or the sender's avatar_url the server
// cached), exactly as message rows draw it; the bot glyph only when it has none.
// Exports BotAvatar and BotGlyph. Dependencies: SwiftUI, AgentAvatarView, AgentAvatarStore, Theme.

import HibossKit
import SwiftUI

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

    /// True when the named sender is an integration, so its session shows this mark.
    @MainActor
    static func isBot(_ agentName: String?, avatars: AgentAvatarStore?) -> Bool {
        guard let agentName else { return false }
        return avatars?.isIntegration(name: agentName) == true
    }
}

struct BotGlyph: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "dot.radiowaves.left.and.right")
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(Theme.live)
            .frame(width: size, height: size)
            .background(Theme.liveSoft, in: Circle())
            .accessibilityHidden(true)
    }
}
