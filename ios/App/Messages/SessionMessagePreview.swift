// The readable start of a message's details, shown under its title in a session transcript.
// Exports SessionMessagePreview (pure text) and ThreadMessageBody (preview, then the full details).
// Dependencies: HibossKit MessageMarkdown, MediaMarkdownView and SessionThreads.hasDetails.

import HibossKit
import SwiftUI

enum SessionMessagePreview {
    /// Prose lines of the details, without code, copy blocks, embeds or table rows, which only
    /// read well in full; a card reads as its one-line placeholder. nil when the details hold no prose.
    static func text(_ message: HistoryMessage) -> String? {
        guard let content = message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty, content != message.body.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        let title = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = MessageMarkdown.blocks(content).flatMap { block -> [String] in
            switch block.kind {
            case .paragraph, .heading, .quote:
                return block.text.components(separatedBy: .newlines)
            case let .item(marker):
                return ["\(marker) \(block.text)"]
            case .card:
                return [MessageCardFences.placeholder(MessageCard.label(block.text))]
            default:
                return []
            }
        }
        .map { $0.trimmingCharacters(in: .whitespaces) }
        // A heading or first line that restates the title would repeat it under itself.
        .filter { !$0.isEmpty && !$0.hasPrefix("|") && !$0.hasPrefix("![") && $0 != "---" && $0 != title }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The preview already says everything: short prose only, nothing filtered out, no files.
    static func isComplete(_ message: HistoryMessage) -> Bool {
        guard let preview = text(message), message.metadata?.files.isEmpty ?? true,
              let content = message.content else { return false }
        let prose = MessageMarkdown.blocks(content).allSatisfy {
            switch $0.kind { case .paragraph, .heading, .quote, .item: true; default: false }
        }
        return prose && !content.contains("|") && !content.contains("![")
            && preview.split(separator: "\n").count <= 3 && preview.count <= 160
    }
}

/// A transcript message opens in the current navigation stack, including when shown in a split view.
struct SessionMessageDetailLink<Label: View>: View {
    let message: HistoryMessage
    let store: InboxStore
    @ViewBuilder let label: Label

    var body: some View {
        NavigationLink {
            MessageDetailView(store: store, messageID: message.id, openedFromTranscript: true)
        } label: {
            label.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Complete short prose stays readable at any width. Longer content can also expand in place.
struct ThreadMessageBody: View {
    let message: HistoryMessage
    let store: InboxStore
    @State private var expanded = false

    var body: some View {
        if SessionThreads.hasDetails(message) {
            let complete = SessionMessagePreview.isComplete(message)
            VStack(alignment: .leading, spacing: Space.xs) {
                if expanded {
                    if let content = message.content, content != message.body {
                        MediaMarkdownView(content).font(.subheadline)
                    }
                    ForEach(message.metadata?.files ?? [], id: \.self) { file in
                        Label { Text(verbatim: file) } icon: { Image(systemName: "doc") }
                            .font(.footnote).foregroundStyle(Theme.ink2)
                    }
                } else if let preview = SessionMessagePreview.text(message) {
                    SessionMessageDetailLink(message: message, store: store) {
                        Text(MessageMarkdown.inline(preview)).font(.subheadline).foregroundStyle(Theme.ink2)
                            .lineLimit(complete ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("session-message-preview")
                }
                if !complete {
                    Button { expanded.toggle() } label: {
                        (expanded ? Text("Show less") : Text("Show more"))
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: ControlMetric.minTap, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("session-message-more")
                }
            }
        }
    }
}
