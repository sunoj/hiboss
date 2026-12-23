// Sessions list grouped Needs you / Working / Idle, with History (messages, completed) in the toolbar.
// Exports: ActivityView and HistoryRoute; the shell owns the path for deep links.
// Dependencies: SwiftUI, HibossKit SessionDirectory/SessionGrouping, InboxStore, and SessionRow.

import HibossKit
import SwiftUI

/// The Sessions history list: all messages and completed decisions.
struct HistoryRoute: Hashable {}

struct ActivityView: View {
    @ObservedObject var store: InboxStore
    let onFirstSession: (SessionRoute) -> Void

    @AppStorage private var pinData: Data

    init(store: InboxStore, connection: ConnectionStore, onFirstSession: @escaping (SessionRoute) -> Void,
         search: Binding<String>, showsAllIdle: Binding<Bool>) {
        self.store = store
        self.onFirstSession = onFirstSession
        _search = search
        _showsAllIdle = showsAllIdle
        let account = connection.config.map { SessionReadAccount(config: $0).storageKey }
        let scope = account ?? (isDemoMode ? "demo" : "disconnected")
        _pinData = AppStorage(wrappedValue: Data(), "hiboss.sessionPins." + scope)
    }

    private var pins: [SessionPin] {
        (try? JSONDecoder().decode([SessionPin].self, from: pinData)) ?? []
    }

    private func togglePin(_ pin: SessionPin) {
        var updated = pins
        if updated.contains(where: { $0.id == pin.id }) { updated.removeAll { $0.id == pin.id } }
        else { updated.insert(pin, at: 0) }
        if let data = try? JSONEncoder().encode(updated) { pinData = data }
    }

    @Environment(\.routeSelection) private var routeSelection
    @Environment(\.projectSessions) private var inventory

    @Environment(\.listColumnBesideDetail) private var besideDetail

    @Binding var search: String
    @Binding var showsAllIdle: Bool
    /// Idle sessions shown before "Show more"; idle is the longest and least urgent group.
    private static let idleLimit = 3

    private var matchingMessages: [HistoryMessage] {
        store.history.filter {
            [$0.body, $0.plainContent, $0.agentName, $0.sessionLabel].compactMap { $0 }
                .joined(separator: " ").localizedCaseInsensitiveContains(search)
        }
    }

    private func isEmpty(_ directory: SessionDirectory) -> Bool {
        ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSIONS_EMPTY"] == "1"
            || (pins.isEmpty && (directory.needsYou + directory.working + directory.idle).isEmpty)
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
        .toolbarTitleDisplayMode(besideDetail ? .automatic : .inlineLarge)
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
        _ title: Text, sessions: [SessionListEntry], decisions: [AttentionItem] = [], limit: Int? = nil,
        pinned: Bool = false
    ) -> some View {
        let matches = sessions.filter(matchesSearch)
        if !matches.isEmpty {
            let shown = limit.map { Array(matches.prefix($0)) } ?? matches
            Section {
                ForEach(shown) { session in
                    RouteLink(value: session.route) {
                        if let summary = session.summary {
                            let decision = decisions.first {
                                SessionGrouping.sessionKey(for: $0.message) == session.id
                            }?.message
                            SessionRow(session: summary, priority: decision?.priorityValue,
                                       question: decision?.messageText.title)
                        } else {
                            Label { Text(verbatim: session.pin.label) } icon: { Image(systemName: "pin.fill") }
                                .frame(minHeight: ControlMetric.minTap)
                        }
                    }
                    .accessibilityIdentifier("activity-session-\(session.id)")
                    .accessibilityHint("Opens the session")
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        pinButton(session.pin, pinned: pinned).tint(.accentColor)
                    }
                    .contextMenu { pinButton(session.pin, pinned: pinned) }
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

    private func pinButton(_ pin: SessionPin, pinned: Bool) -> some View {
        Button { togglePin(pin) } label: {
            if pinned { Label("Unpin session", systemImage: "pin.slash") }
            else { Label("Pin session", systemImage: "pin") }
        }
    }

    private func matchesSearch(_ session: SessionListEntry) -> Bool {
        search.isEmpty || [session.pin.label, session.pin.branch, session.summary?.agentName, session.summary?.statusText,
                           inventory.first { $0.id == session.id }?.nickname]
            .compactMap { $0 }.joined(separator: " ").localizedCaseInsensitiveContains(search)
    }

    private func sessions(_ snapshot: TodaySnapshot) -> some View {
        let directory = snapshot.sessionDirectory
        let groups = SessionListGroups(directory, pins: pins)
        let selected = routeSelection?.selected?.base as? SessionRoute
        let first = selected.flatMap { route in groups.all.first { $0.id == route.id } } ?? groups.all.first
        let initialRoute = routeSelection != nil && !isEmpty(directory)
            ? first?.route : nil
        return ListStateView(
            isLoading: !store.didLoad || store.isRefreshing,
            error: store.loadError,
            isEmpty: isEmpty(directory) && search.isEmpty,
            emptyIcon: "square.stack.3d.up",
            emptyTitle: String(localized: "No sessions yet"),
            emptyDetail: String(localized: "Agent sessions appear here as they report in.")
                + "\n\nhiboss setup hooks --global",
            loadingTitle: String(localized: "Loading sessions…"),
            hasLoaded: store.didLoad || !pins.isEmpty,
            onRetry: { await store.refresh() }
        ) {
            List {
                if search.isEmpty { summary(directory) }
                sessionSection(Text("Pinned"), sessions: groups.pinned, decisions: snapshot.decisions, pinned: true)
                sessionSection(Text("Needs you"), sessions: groups.needsYou,
                               decisions: snapshot.decisions)
                sessionSection(Text("Working"), sessions: groups.working)
                sessionSection(Text("Idle"), sessions: groups.idle,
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
            .scrollContentBackground(.hidden)
            .listSectionSpacing(Space.l)
            .contentMargins(.top, 0, for: .scrollContent)
            .overlay {
                if !search.isEmpty, matchingMessages.isEmpty,
                   !groups.all.contains(where: matchesSearch) {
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

    private func summary(_ directory: SessionDirectory) -> some View {
        HStack(spacing: Space.xxs) {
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
}

/// Only identity and display fields survive eviction from recent history.
struct SessionPin: Codable, Identifiable {
    let id: String
    let label: String
    let branch: String?
}

struct SessionListEntry: Identifiable {
    let pin: SessionPin
    let summary: TodaySession?
    var id: String { pin.id }
    var route: SessionRoute { SessionRoute(id: id, label: pin.label) }

    init(_ summary: TodaySession) {
        self.summary = summary
        pin = SessionPin(id: summary.id, label: summary.localizedLabel, branch: summary.branch)
    }

    init(saved pin: SessionPin) {
        self.pin = pin
        summary = nil
    }
}

struct SessionListGroups {
    let pinned: [SessionListEntry]
    let needsYou: [SessionListEntry]
    let working: [SessionListEntry]
    let idle: [SessionListEntry]
    var all: [SessionListEntry] { pinned + needsYou + working + idle }

    init(_ directory: SessionDirectory, pins: [SessionPin]) {
        let sessions = directory.needsYou + directory.working + directory.idle
        let lookup = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(pins.map(\.id))
        pinned = pins.map { pin in lookup[pin.id].map(SessionListEntry.init) ?? SessionListEntry(saved: pin) }
        needsYou = directory.needsYou.filter { !ids.contains($0.id) }.map(SessionListEntry.init)
        working = directory.working.filter { !ids.contains($0.id) }.map(SessionListEntry.init)
        idle = directory.idle.filter { !ids.contains($0.id) }.map(SessionListEntry.init)
    }
}
