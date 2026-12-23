// Decision provenance and content facts, preserving the message's original evidence.
// Exports DecisionContextCard and DecisionProvenance; absent facts are never inferred.
// Dependencies: HibossKit HistoryMessage/ProjectSession and native text selection.

import HibossKit
import SwiftUI

struct DecisionProvenance: View {
    let message: HistoryMessage
    var session: ProjectSession?
    let showsDeadline: Bool
    @Environment(\.projectSessions) private var inventory

    var body: some View {
        let title = message.detailNavigationTitle
        let branch = MessagePresentation.additionalBranch(message.sessionBranch, in: title)
        let agent = MessagePresentation.agentLine(agent: message.agentName ?? session?.agentName,
                                                  host: session?.host, title: title)
        HStack(alignment: .top, spacing: Space.s) {
            ProjectAvatarView(project: session?.avatarProject
                              ?? inventory.project(sessionID: message.sessionId, label: message.project ?? ""),
                              size: AvatarSize.compact)
            VStack(alignment: .leading, spacing: Space.xxs) {
                if let branch {
                    Text(verbatim: branch).font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) { context(agent: agent) }.fixedSize()
                    VStack(alignment: .leading, spacing: Space.xxs) { context(agent: agent) }
                }
                .font(.footnote).foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 0)
            if showsDeadline, message.isDecision, let deadline = message.expirationDate, deadline > .now {
                CountdownText(deadline: deadline).font(.footnote).foregroundStyle(Theme.ink2)
                    .fixedSize().accessibilityIdentifier("decision-deadline")
            } else if showsDeadline, message.isDecision, message.expirationDate == nil {
                Text("No deadline").font(.footnote).foregroundStyle(Theme.ink2).fixedSize()
            }
        }
        .accessibilityIdentifier("decision-provenance")
    }

    @ViewBuilder private func context(agent: String?) -> some View {
        if let agent { Text(verbatim: agent) }
        if let date = message.createdDate { RecordedTimeText(date: date) }
    }
}

struct DecisionContextCard: View {
    let message: HistoryMessage

    var body: some View {
        if let content = message.supplementalContent {
            MediaMarkdownView(content)
                .font(.subheadline).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .hbCard()
                .accessibilityIdentifier("decision-facts")
        }
    }
}
