// Details beneath a message's decision: who asked, where, when; routing facts collapsed.
// Exports: MessageDetailsCard and SessionLinkRow, the navigation row above it.
// Dependencies: SwiftUI, HibossKit HistoryMessage, AttributeRow, MessageMeta, Theme.

import HibossKit
import SwiftUI

struct MessageDetailsCard: View {
    let message: HistoryMessage
    @State private var showsMore = false

    var body: some View {
        DisclosureGroup(isExpanded: $showsMore) {
            rows.padding(.top, Space.s)
        } label: {
            Text("Details").frame(minHeight: ControlMetric.minTap, alignment: .leading)
                .padding(.vertical, -Space.s)
        }
        .accessibilityIdentifier("message-more-information")
        .hbCard()
    }

    var rows: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            primaryRows
            Divider()
            moreRows
        }
    }

    @ViewBuilder private var primaryRows: some View {
        AttributeRow(icon: "cpu", label: "Agent") {
            Text(verbatim: message.displayName)
        }
        if let session = trimmed(message.sessionLabel) {
            AttributeRow(icon: "square.stack.3d.up", label: "Session") {
                Text(verbatim: session)
            }
        }
        if let branch = trimmed(message.sessionBranch) {
            AttributeRow(icon: "arrow.triangle.branch", label: "Branch") {
                Text(verbatim: branch).monospaced()
            }
        }
        if let date = message.createdDate {
            AttributeRow(icon: "clock", label: "Asked") {
                RecordedTimeText(date: date)
            }
        }
        let p = MessageAttributeStyle.priority(message.priority)
        AttributeRow(icon: p.icon, tint: p.tint, label: "Priority") {
            Text(verbatim: MessageMeta.localizedPriorityName(message.priority))
        }
        let files = message.metadata?.files ?? []
        if !files.isEmpty {
            AttributeRow(icon: "doc.text", label: "Files") {
                Text(verbatim: files.map { $0.split(separator: "/").last.map(String.init) ?? $0 }
                    .formatted(.list(type: .and, width: .narrow)))
            }
        }
    }

    @ViewBuilder private var moreRows: some View {
        AttributeRow(icon: MessageAttributeStyle.directionIcon(message.direction), label: "Direction") {
            Text(verbatim: MessageAttributeStyle.directionLabel(message.direction))
        }
        let glyph = MessageMeta.typeGlyph(message.type)
        AttributeRow(icon: glyph.icon, label: "Type") {
            Text(verbatim: glyph.label)
        }
        if let mode = trimmed(message.mode) {
            AttributeRow(icon: MessageAttributeStyle.mode(mode), label: "Mode") {
                Text(verbatim: MessageMeta.localizedModeName(mode))
            }
        }
        if let channel = trimmed(message.channel) {
            AttributeRow(icon: MessageAttributeStyle.channel(channel), label: "Channel") {
                Text(verbatim: AnswerSource.label(channel))
            }
        }
        let status = MessageAttributeStyle.status(message.status)
        AttributeRow(icon: status.icon, tint: status.tint, label: "Status") {
            Text(verbatim: MessageMeta.localizedStatusName(message.status))
        }
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

/// A navigation row like Details below it: the answer controls above keep the emphasis.
struct SessionLinkRow: View {
    var body: some View {
        HStack {
            Label("Open session", systemImage: "text.alignleft")
            Spacer(minLength: Space.xs)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink3).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.ink)
        .frame(minHeight: ControlMetric.fullWidth)
        .padding(.horizontal, Space.m)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .contentShape(Rectangle())
    }
}
