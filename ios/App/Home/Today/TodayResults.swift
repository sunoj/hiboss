// Today working sessions and delivered messages with their attachment previews.
// Exports TodayResults: content-first rows with one identity line, using the shared projection.
// Dependencies: SwiftUI, HibossKit, SessionRoute, MessageAttachmentView, and Theme.

import HibossKit
import SwiftUI

struct TodayResults: View {
    @Environment(\.projectSessions) private var inventory
    let snapshot: TodaySnapshot
    let limit: Int
    let open: (TodayResultRoute) -> Void
    @State private var expanded = false

    /// A session waiting on the boss is already a card above, so it is not listed as working too.
    private var working: [TodaySession] { snapshot.sessionDirectory.working }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if !working.isEmpty {
                section(Text("Working"), count: working.count) {
                    ForEach(Array(working.prefix(expanded ? .max : limit).enumerated()), id: \.element.id) { index, session in
                        if index > 0 { rowDivider }
                        Button {
                            open(.session(SessionRoute(id: session.id, label: session.projectLabel)))
                        } label: {
                            sessionRow(session)
                        }
                        .buttonStyle(TodayRowButtonStyle())
                        .accessibilityIdentifier("today-working-\(session.id)")
                    }
                    if !expanded && working.count > limit {
                        rowDivider
                        Button { expanded = true } label: {
                            Text("Show \(String(working.count - limit)) more")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 16)
                        }
                        .buttonStyle(.plain).foregroundStyle(Theme.link)
                    }
                }
            }
            if !snapshot.delivered.isEmpty {
                section(Text("Delivered")) {
                    ForEach(Array(snapshot.delivered.enumerated()), id: \.element.id) { index, message in
                        if index > 0 { rowDivider }
                        deliveredRow(message)
                    }
                }
            }
        }
        .padding(.horizontal, Space.m)
    }

    /// Grouped separator, inset from the card edge. Leading tiles differ in width.
    private var rowDivider: some View {
        Divider().padding(.leading, Space.m)
    }

    /// A secondary list under Today's primary section: a footnote header and one grouped card.
    private func section<Content: View>(
        _ title: Text, count: Int? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                title.hbSectionHeader()
                Spacer()
                if let count { Text(verbatim: count.formatted()).font(.footnote).foregroundStyle(Theme.ink3) }
            }
            VStack(spacing: 0) { content() }
                .background(Theme.surface, in: groupedShape)
                .clipShape(groupedShape)
        }
    }

    private var groupedShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
    }

    /// Content first: the latest status leads, one meta line carries who and when.
    private func sessionRow(_ session: TodaySession) -> some View {
        let project = inventory.first { $0.id == session.id }?.label ?? session.projectLabel
        let branch = MessagePresentation.additionalBranch(session.branch, in: project)
        let title = [project, branch].compactMap { $0 }.joined(separator: " / ")
        return HStack(spacing: 12) {
            Circle().fill(Theme.live).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !session.statusText.isEmpty {
                    Text(verbatim: session.statusText).font(.footnote).foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            SessionReadIndicator(sessionID: session.id, needsYou: session.needsYou)
            if let date = session.lastActivityDate {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Text(verbatim: RelativeTime.short(from: date, now: context.date))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Theme.ink3)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
    }

    private func deliveredRow(_ message: HistoryMessage) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            Button { open(.message(message.id)) } label: {
                HStack(alignment: .top, spacing: Space.s) {
                    TodayRowAvatar(project: deliveredProject(message), agent: message.displayName,
                                   lookupName: message.agentName)
                    deliveredText(message)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap, alignment: .leading)
            }
            .buttonStyle(TodayRowButtonStyle())
            .accessibilityIdentifier("today-delivered-\(message.id.rawValue)")
            if let attachment = message.metadata?.attachment {
                attachmentThumbnail(attachment)
            }
            // The chevron ends every row at the same edge, after any thumbnail.
            Button { open(.message(message.id)) } label: { disclosure.padding(.top, Space.xxs) }
                .buttonStyle(TodayRowButtonStyle())
                .accessibilityHidden(true)
        }
        .padding(Space.s)
    }

    private func deliveredProject(_ message: HistoryMessage) -> ProjectIdentity {
        inventory.project(sessionID: message.sessionId, label: message.project ?? "")
    }

    private func deliveredText(_ message: HistoryMessage) -> some View {
        let inventoryRow = inventory.first { $0.id == message.sessionId }
        let identity = TodayRowIdentity.make(
            label: inventoryRow?.label ?? message.sessionLabel, fallback: message.project ?? message.displayName,
            nickname: inventoryRow?.nickname, branch: message.sessionBranch, host: inventoryRow?.host,
            agent: message.displayName)
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text(verbatim: message.body).font(.hbSmall.weight(.semibold)).foregroundStyle(Theme.ink)
                .lineLimit(1)
            MessageReactions(message: message)
            if let attachment = message.metadata?.attachment, attachment.kind == .file {
                Text(verbatim: attachment.filename).font(.hbFootnote).foregroundStyle(Theme.ink2)
                    .lineLimit(1).truncationMode(.middle)
                    .accessibilityIdentifier("today-delivered-filename")
            }
            metaLine(identity, date: message.createdDate)
        }
    }

    /// One line: project in emphasis, then nickname, branch and device, then the time,
    /// which never truncates; the identity gives way first.
    private func metaLine(_ identity: TodayRowIdentity, date: Date?) -> some View {
        HStack(spacing: Space.xxs) {
            (Text(verbatim: identity.project).fontWeight(.semibold).foregroundColor(Theme.ink2)
                + Text(verbatim: identity.detail.isEmpty ? "" : " · " + identity.detail.joined(separator: " · ")))
                .lineLimit(1).truncationMode(.tail)
                .accessibilityLabel(Text(verbatim: identity.text))
            if let date {
                Text(verbatim: "·").accessibilityHidden(true)
                RecordedTimeText(date: date).fixedSize().layoutPriority(1)
            }
        }
        .font(.hbFootnote).foregroundStyle(Theme.ink3)
    }

    private var disclosure: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink3)
            .accessibilityHidden(true)
    }

    /// Trailing, so every row's text starts at the same edge.
    private let thumbnailSide: CGFloat = 48

    private var mediaShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
    }

    @ViewBuilder private func attachmentThumbnail(_ attachment: MessageAttachment) -> some View {
        switch attachment.kind {
        case .image:
            MessageAttachmentView(attachment: attachment).frame(width: thumbnailSide, height: thumbnailSide)
                .clipShape(mediaShape)
        case .file:
            if MediaFileKind.kind(filename: attachment.filename) != nil {
                MessageAttachmentView(attachment: attachment).frame(width: thumbnailSide, height: thumbnailSide)
                    .clipShape(mediaShape)
            } else {
                Link(
                    destination: attachment.url
                ) {
                    Image(systemName: "doc").font(.title3)
                        .frame(width: thumbnailSide, height: thumbnailSide)
                        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Radius.medium,
                                                                        style: .continuous))
                }
                .accessibilityLabel(Text(verbatim: attachment.filename))
            }
        }
    }

}

/// Pressed rows darken in place. Plain buttons would drop that cue.
private struct TodayRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Theme.surface2 : Color.clear)
    }
}
