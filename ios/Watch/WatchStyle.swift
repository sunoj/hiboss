// Small pieces the Watch screens share: priority chip, deadline line, unreachable banner, notices.
// Exports DecisionHeader, PriorityChip, DeadlineLine, UnreachableBanner, WatchNotice, watchMarkdown.
// Dependencies: SwiftUI, WatchShared.

import SwiftUI

/// High and critical decisions; the word as well as the colour.
struct PriorityChip: View {
    var body: some View {
        Label("Urgent", systemImage: "exclamationmark.triangle.fill")
            .font(.caption2.weight(.semibold)).foregroundStyle(.orange)
            .labelStyle(.titleAndIcon)
    }
}

/// Priority on its own line above "agent · project", so a long origin wraps instead of truncating.
struct DecisionHeader: View {
    let decision: WatchDecision

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if decision.urgent { PriorityChip() }
            Text(verbatim: decision.origin).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// "Default 'Hold' in 12 min", "Expires in 4 min · no default" or "No deadline".
/// A default is what the agent does automatically, never an answer from the boss.
struct DeadlineLine: View {
    let deadline: WatchDeadline

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            line(at: context.date).font(.footnote)
        }
    }

    @ViewBuilder
    private func line(at now: Date) -> some View {
        switch deadline {
        case let .defaultAt(date, option) where date > now:
            Label { Text("Default “\(option)” \(date, format: .relative(presentation: .named))") }
                icon: { Image(systemName: "clock") }
                .foregroundStyle(.orange)
        case let .expiresAt(date) where date > now:
            Label { Text("Expires \(date, format: .relative(presentation: .named)) · no default") }
                icon: { Image(systemName: "clock") }
                .foregroundStyle(.orange)
        case .defaultAt, .expiresAt:
            Text("Past its deadline").foregroundStyle(.secondary)
        case .none:
            Text("No deadline").foregroundStyle(.secondary)
        }
    }
}

struct UnreachableBanner: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("iPhone not reachable", systemImage: "iphone.slash")
                .font(.footnote.weight(.semibold)).foregroundStyle(.orange)
            Text("Answers can't be sent until the iPhone is back. They aren't queued.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .listRowBackground(Color.orange.opacity(0.16).clipShape(RoundedRectangle(cornerRadius: 12)))
    }
}

/// Inline Markdown (bold, links, code) with its line breaks kept; plain text when it does not parse.
func watchMarkdown(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
}

struct WatchNotice: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
                Text(title).font(.headline)
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 8)
        }
    }
}
