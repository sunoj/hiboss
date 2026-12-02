// Sessions list grouped Needs you / Working / Idle, with History (messages, completed) in the toolbar.
// Exports: ActivityView and HistoryRoute; the shell owns the path for deep links.
// Dependencies: SwiftUI, HibossKit SessionDirectory/SessionGrouping, InboxStore, and SessionRow.

import HibossKit
import SwiftUI

/// The Sessions history list: all messages and completed decisions.
struct HistoryRoute: Hashable {}

struct ActivityView: View {
    @ObservedObject var store: InboxStore
    @ObservedObject var connection: ConnectionStore
    let onFirstSession: (SessionRoute) -> Void

    @Environment(\.routeSelection) private var routeSelection
    @Environment(\.projectSessions) private var inventory

    @Environment(\.listColumnBesideDetail) private var besideDetail

    @Binding var search: String
    @Binding var showsAllIdle: Bool
    /// Idle sessions shown before "Show more"; idle is the longest and least urgent group.
    private static let idleLimit = 3

    private var matchingMessages: [HistoryMessage] {
        store.history.filter {
            [$0.body, $0.content, $0.agentName, $0.sessionLabel].compactMap { $0 }
                .joined(separator: " ").localizedCaseInsensitiveContains(search)
        }
    }

    private func isEmpty(_ directory: SessionDirectory) -> Bool {
        ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSIONS_EMPTY"] == "1"
            || (directory.needsYou + directory.working + directory.idle).isEmpty
    }

    var body: some View {
        if besideDetail {
            directoryView
                .toolbarBackground(.regularMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        } else {
            directoryView
        }
    }

    private var directoryView: some View {
        let snapshot = store.todaySnapshot(now: .now)
        let directory = snapshot.sessionDirectory
        return VStack(spacing: 0) {
            if isEmpty(directory) && store.history.isEmpty && search.isEmpty {
                sessions(snapshot)
            } else {
                sessions(snapshot)
                    .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                                prompt: "Search sessions and messages")
            }
        }
        .navigationTitle("Sessions")
        .navigationBarTitleDisplayMode(.large)
        .background(Theme.paper)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ConnectionDot(state: store.connectionState, retriesFailures: store.isReady)
                    .accessibilityIdentifier("sessions-connection")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: HistoryRoute()) { Image(systemName: "clock.arrow.circlepath") }
                    .accessibilityLabel("History")
                    .accessibilityIdentifier("sessions-history")
            }
        }
    }

    /// An empty bucket shows nothing: a lone "Needs you" header with no rows reads as a fault.
    @ViewBuilder
    private func sessionSection(
        _ title: Text, sessions: [TodaySession], decisions: [AttentionItem] = [], limit: Int? = nil
    ) -> some View {
        let matches = sessions.filter(matchesSearch)
        if !matches.isEmpty {
            let shown = limit.map { Array(matches.prefix($0)) } ?? matches
            Section {
                ForEach(shown) { session in
                    RouteLink(value: SessionRoute(id: session.id, label: session.localizedLabel)) {
                        let priority = decisions.first {
                            SessionGrouping.sessionKey(for: $0.message) == session.id
                        }?.message.priorityValue
                        SessionRow(session: session, priority: priority)
                    }
                    .accessibilityIdentifier("activity-session-\(session.id)")
                    .accessibilityHint("Opens the session")
                }
                if shown.count < matches.count {
                    Button("Show \(String(matches.count - shown.count)) more") { showsAllIdle = true }
                        .frame(minHeight: ControlMetric.minTap)
                        .accessibilityIdentifier("sessions-show-more")
                }
            } header: {
                HStack {
                    title.hbSectionHeader().textCase(nil)
                    Spacer()
                    Text(verbatim: String(matches.count)).font(.hbFootnote).foregroundStyle(Theme.ink3)
                }
            }
        }
    }

    private func matchesSearch(_ session: TodaySession) -> Bool {
        search.isEmpty || [session.localizedLabel, session.branch, session.agentName, session.statusText,
                           inventory.first { $0.id == session.id }?.nickname]
            .compactMap { $0 }.joined(separator: " ").localizedCaseInsensitiveContains(search)
    }

    private func sessions(_ snapshot: TodaySnapshot) -> some View {
        let directory = snapshot.sessionDirectory
        let first = directory.needsYou.first ?? directory.working.first ?? directory.idle.first
        let initialRoute = routeSelection != nil && !isEmpty(directory)
            ? first.map { SessionRoute(id: $0.id, label: $0.localizedLabel) } : nil
        return ListStateView(
            isLoading: !store.didLoad || store.isRefreshing,
            error: store.loadError,
            isEmpty: isEmpty(directory) && search.isEmpty,
            emptyIcon: "square.stack.3d.up",
            emptyTitle: String(localized: "No sessions yet"),
            emptyDetail: String(localized: "Agent sessions appear here as they report in.")
                + "\n\nhiboss setup hooks --global",
            loadingTitle: String(localized: "Loading sessions…"),
            hasLoaded: store.didLoad,
            onRetry: { await store.refresh() }
        ) {
            List {
                if search.isEmpty {
                    HStack(spacing: Space.xs) {
                        Text(verbatim: (directory.needsYou.count + directory.working.count).formatted())
                        Text("Active")
                        Text(verbatim: "·")
                        Text(directory.idle.count, format: .number)
                        Text("Idle")
                    }
                    .font(.subheadline).foregroundStyle(Theme.ink2)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                }
                sessionSection(Text("Needs you"), sessions: directory.needsYou, decisions: snapshot.decisions)
                sessionSection(Text("Working"), sessions: directory.working)
                sessionSection(Text("Idle"), sessions: directory.idle,
                               limit: search.isEmpty && !showsAllIdle ? Self.idleLimit : nil)
                if !search.isEmpty && !matchingMessages.isEmpty {
                    Section("Messages") {
                        ForEach(matchingMessages) { message in
                            RouteLink(value: message.id) {
                                HistoryRow(message: message,
                                           answerability: store.answerability(for: message.id))
                            }
                                .accessibilityIdentifier("session-search-message-\(message.id.rawValue)")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if !search.isEmpty, matchingMessages.isEmpty,
                   !(directory.needsYou + directory.working + directory.idle).contains(where: matchesSearch) {
                    ContentUnavailableView.search(text: search)
                        .accessibilityIdentifier("sessions-search-empty")
                }
            }
        }
        .onChange(of: initialRoute, initial: true) { _, route in
            if let route { onFirstSession(route) }
        }
        .refreshable { await store.refresh() }
    }
}
