// Session title metadata, connection status, and the on-demand session inspector.
// Dependencies: SwiftUI, HibossKit, session facts, and project peer presentation.

import HibossKit
import SwiftUI

struct SessionThreadDetails: View {
    let title: String
    @ObservedObject var facts: SessionFactsStore
    @ObservedObject var store: InboxStore
    let sessionID: String
    let onHistory: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let session = facts.session {
                        SessionFactsHeader(session: session)
                        if let nickname = session.nickname { Text(verbatim: nickname).font(.footnote) }
                        TimelineView(.everyMinute) { context in
                            ProjectPeersView(peers: RecentProjectPeers.all(
                                current: session, sessions: facts.sessions,
                                messages: store.history, now: context.date
                            ))
                        }
                    }
                    if let error = facts.error {
                        Text(verbatim: error).font(.footnote).foregroundStyle(Theme.ink2)
                        RetryButton {
                            await facts.load(id: sessionID, api: store.api as? any SessionsServing)
                        }
                    }
                    Button(action: onHistory) {
                        Label("Message history", systemImage: "clock.arrow.circlepath")
                    }
                    .frame(minHeight: ControlMetric.minTap)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.m)
            }
            .navigationTitle(Text(verbatim: title)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct SessionThreadStatus: View {
    let session: ProjectSession?
    let agent: String?
    let hasDecision: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let age = session?.lastSeenDate.map { date in
                Duration.seconds(max(0, context.date.timeIntervalSince(date))).formatted(
                    .units(allowed: [.days, .hours, .minutes, .seconds],
                           width: .abbreviated, maximumUnitCount: 1)
                )
            }
            let status = hasDecision ? String(localized: "Waiting on you") : session?.statusText
            let line = [SessionAgentDisplay.name(agent), status, age]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty {
                Text(verbatim: line).font(.footnote).foregroundStyle(Theme.ink2)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct SessionConnectionSymbol: View {
    let state: ConnectionState
    let onRefresh: () -> Void

    var body: some View {
        Button(action: onRefresh) {
            Image(systemName: glyph)
                .foregroundStyle(state == .connected ? Theme.positive : Theme.ink2)
        }
        .accessibilityLabel(Text("Connection: \(state.label)"))
        .accessibilityIdentifier("session-connection")
    }

    private var glyph: String {
        switch state {
        case .connected: "dot.radiowaves.left.and.right"
        case .connecting: "arrow.trianglehead.clockwise"
        case .disconnected, .failed: "wifi.slash"
        }
    }
}

struct SessionTranscriptStatus: View {
    @ObservedObject var stream: SessionStreamStore
    let isDirect: Bool

    @ViewBuilder var body: some View {
        if stream.usesHistory {
            Text(verbatim: historyNote).font(.footnote).foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Space.xs)
                .accessibilityIdentifier("session-history-note")
            if !isDirect {
                RetryButton { await stream.refresh() }
            }
        } else if stream.loadError != nil || stream.connectionState != .connected || stream.isLoading {
            HStack {
                Text(verbatim: stream.loadError ?? (stream.isLoading
                    ? String(localized: "Refreshing…") : String(localized: "Reconnecting transcript.")))
                    .font(.footnote).foregroundStyle(Theme.ink2)
                    .accessibilityIdentifier("list-stale-banner")
                Spacer()
                RetryButton(compact: true) { await stream.refresh() }
            }
            .padding(.vertical, Space.xs)
        }
    }

    private var historyNote: String {
        isDirect
            ? String(localized: "Showing messages sent without a session.")
            : String(localized: "This session is no longer available. Showing its saved messages.")
    }
}

struct SessionEarlierEvents: View {
    @ObservedObject var stream: SessionStreamStore

    var body: some View {
        VStack(alignment: .leading) {
            if stream.isBackfilling {
                PendingStateView(title: String(localized: "Loading earlier events…"),
                                 onRetry: { await stream.refresh() })
            } else {
                Button("Load earlier events") { Task { await stream.loadEarlier() } }
                    .buttonStyle(.bordered).frame(minHeight: ControlMetric.minTap)
            }
        }
        .padding(.vertical, Space.xs)
        .onAppear { Task { await stream.loadEarlier() } }
    }
}
