// Session transcript: live events or cached history, with scroll lock and in-place decisions.
// Exports: SessionMessagesView bound to SessionStreamStore, InboxStore and SessionRoute.
// Dependencies: SwiftUI, HibossKit SessionStreamStore, and native navigation.

import HibossKit
import SwiftUI
import UIKit

struct SessionMessagesView: View {
    let showsConnectionIndicator: Bool
    let route: SessionRoute
    let api: (any SessionStreamServing)?
    @ObservedObject var store: InboxStore
    let panels: PanelsModel?
    @StateObject private var facts = SessionFactsStore()
    @Environment(\.projectSessions) private var inventory
    @StateObject private var stream: SessionStreamStore
    @Environment(\.scenePhase) private var scenePhase
    private var hasLoaded: Bool { stream.didLoad || stream.usesHistory }
    @State private var actionNote: String?
    @State private var showsHistory = false
    @State private var wantsHistory = false
    @State private var showsDetails = false
    @State private var selectedReplyID: MessageID?
    @Environment(\.colorScheme) private var colorScheme
    @State private var notes: [SessionNote] = []
    @State private var canCreateNotes = false
    @State private var notesError: String?
    @State private var jumpToLatestRequest = 0
    @State private var sentNoteID: String?
    @State private var focusedHistoryMessage: MessageID?

    init(route: SessionRoute, api: (any SessionStreamServing)?, store: InboxStore,
         panels: PanelsModel? = nil, showsConnectionIndicator: Bool = true) {
        self.showsConnectionIndicator = showsConnectionIndicator
        self.panels = panels
        self.route = route
        self.api = api
        self.store = store
        _stream = StateObject(wrappedValue: SessionStreamStore(sessionID: route.id))
    }
    private var connectedTranscript: some View {
        let messages = SessionThreadMessages.messages(sessionID: route.id, history: store.history,
                                                      events: transcriptEvents,
                                                      requiredInputs: store.requiredInputs)
        let layout = SessionThreads(messages: messages, keepsTimedOutTickets: true) {
            store.answerability(for: $0, now: .distantPast) == .open
        }
        let primaryDecision = layout.needsYou.first { store.answerability(for: $0.id) == .open }?.id
        return VStack(spacing: 0) {
            SessionThreadStatus(session: facts.session(for: route.id), agent: sessionAgent,
                                hasDecision: primaryDecision != nil)
                .padding(.horizontal, Space.m)
            content(layout: layout)
            composer(messages: messages, primaryDecision: primaryDecision)
        }
        .frame(maxWidth: ReadableWidth.maximum)
        .frame(maxWidth: .infinity)
        .background(ground.ignoresSafeArea())
        .navigationTitle(Text(verbatim: threadTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .toolbar { threadToolbar }
        .closesOnRouteTakeover {
            wantsHistory = false
            showsDetails = false
        }
        .sheet(isPresented: $showsDetails, onDismiss: {
            if wantsHistory {
                wantsHistory = false
                showsHistory = true
            }
        }) {
            SessionThreadDetails(title: threadTitle, facts: facts, store: store, sessionID: route.id) {
                wantsHistory = true
                showsDetails = false
            }
        }
        .navigationDestination(isPresented: $showsHistory) {
            MessagesView(store: store, sessionID: route.id).navigationTitle("Messages")
                .toolbar(.visible, for: .tabBar)
        }
    }

    private var observedTranscript: some View {
        connectedTranscript
        .task(id: route.id) {
            await refreshNotes()
            if let api { stream.start(api: api) }
            if route.id != SessionGrouping.directSessionID {
                await facts.load(id: route.id, api: store.api as? any SessionsServing)
            }
        }
        .task(id: route.id) {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await refreshNotes()
            }
        }
        .onDisappear { stream.stop() }
        .onChange(of: store.replyConfirmation) { _, confirmation in
            Task {
                guard confirmation != nil else { return }
                await stream.refresh()
                await refreshNotes()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                stream.resumeFromForeground()
                Task { await refreshNotes() }
            }
        }
        .refreshable {
            await stream.refresh()
            await refreshNotes()
            if route.id != SessionGrouping.directSessionID {
                await facts.load(id: route.id, api: store.api as? any SessionsServing)
            }
            if let panels { await panels.load() }
        }
    }
    private var ground: Color { colorScheme == .dark ? .black : Theme.paper }

    private var threadTitle: String {
        guard let session = facts.session(for: route.id) else { return route.label }
        guard let project = session.projectRef?.slug ?? session.projectSlug,
              let branch = session.branch, !branch.isEmpty else { return session.displayLabel }
        return "\(project) / \(branch)"
    }

    /// The session's project, from the loaded facts or the shared inventory; the route's label
    /// keeps the slot filled (initial and tint) until either arrives. Direct messages have none.
    private var titleProject: ProjectIdentity? {
        guard route.id != SessionGrouping.directSessionID else { return nil }
        return (facts.session(for: route.id) ?? inventory.first { $0.id == route.id })?.avatarProject
            ?? ProjectIdentity(id: route.id, slug: route.label, displayName: route.label)
    }

    @ToolbarContentBuilder private var threadToolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Button { showsDetails = true } label: {
                HStack(spacing: Space.xs) {
                    if let titleProject {
                        ProjectAvatarView(project: titleProject, size: AvatarSize.inline)
                    }
                    Text(verbatim: threadTitle).font(.headline).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("session-title")
        }
        SessionConnectionItem(stream: stream, retriesFailures: store.isReady, visible: showsConnectionIndicator)
        if showsJumpToLive {
            ToolbarItem(placement: .topBarTrailing) { jumpToLiveButton }
        }
    }

    private func composer(messages: [HistoryMessage], primaryDecision: MessageID?) -> some View {
        SessionReplyComposer(targets: SessionReplyTarget.eligible(events: transcriptEvents, store: store,
                                                                  messages: messages),
                             primaryDecision: primaryDecision, store: store, thread: store.threadState(for: route.id),
                             sessionID: route.id,
                             canCreateNotes: canCreateNotes,
                             onNoteSent: { note in
                                 notes.removeAll { $0.id == note.id }
                                 notes.append(note)
                                 sentNoteID = note.id
                                 Task { await refreshNotes() }
                             }, selectedReplyID: $selectedReplyID)
    }
    private var showsJumpToLive: Bool { !stream.isFollowingLive && !stream.usesHistory }

    private func refreshNotes() async {
        guard let api = store.api as? any SessionNotesServing else { return }
        do {
            canCreateNotes = try await api.canCreateSessionNotes()
            guard route.id != SessionGrouping.directSessionID else { return }
            notes = try await api.listSessionNotes(sessionID: route.id)
            notesError = nil
        } catch { notesError = error.localizedDescription }
    }

    var body: some View {
        observedTranscript
        .modifier(SessionReadTracking(inbox: store, sessionID: route.id, events: transcriptEvents))
        .alert(
            String(localized: "Transcript reloaded"),
            isPresented: Binding(
                get: { stream.needsResyncNotice },
                set: { if !$0 { stream.dismissResyncNotice() } }
            )
        ) {
            Button(String(localized: "OK"), role: .cancel) { stream.dismissResyncNotice() }
        } message: {
            Text(String(localized: "History was truncated on the server, so the transcript was reloaded."))
        }
        .alert(
            "Heads up",
            isPresented: Binding(get: { actionNote != nil }, set: { if !$0 { actionNote = nil } }),
            presenting: actionNote
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { note in
            Text(verbatim: note)
        }
    }

    @ViewBuilder private func content(layout: SessionThreads) -> some View {
        if layout.needsYou.isEmpty && layout.conversation.isEmpty
            && transcriptEvents.isEmpty && notes.isEmpty && !stream.usesHistory {
            ListStateView(
                isLoading: !hasLoaded || stream.isLoading,
                error: stream.loadError ?? stream.connectionState.detail,
                isEmpty: true, emptyIcon: "text.alignleft",
                emptyTitle: String(localized: "No events yet"),
                emptyDetail: String(localized: "This session has no transcript events yet."),
                loadingTitle: String(localized: "Loading transcript…"),
                hasLoaded: hasLoaded,
                reconnecting: stream.connectionState != .connected,
                onRetry: { await stream.refresh() }
            ) { EmptyView() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            transcript(layout: layout)
        }
    }

    private func transcript(layout: SessionThreads) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let charts = store.api as? HibossAPI,
                       let latest = transcriptEvents.last(where: {
                           $0.payload?.objectValue?["metadata"]?.objectValue?["source"]?.stringValue == "webhook"
                       }) {
                        FillChartView(api: charts, sessionID: route.id, revision: latest.id)
                            .id(route.id).padding(.horizontal)
                    }
                    SessionConversation(presentation: layout, store: store, sessionAgent: sessionAgent,
                                        onChoose: handleReply, onExpand: { selectedReplyID = $0 },
                                        focusedMessage: route.focusedMessage, notes: notes, notesAPI: store.api as? any SessionNotesServing)
                        .id("conversation-start")
                    if let notesError {
                        Text(verbatim: notesError).font(.footnote).foregroundStyle(Theme.ink2)
                        RetryButton { await refreshNotes() }
                    }
                    if stream.hasEarlier {
                        SessionEarlierEvents(stream: stream)
                    }
                    ForEach(SessionTranscriptLayout.items(from: transcriptEvents.filter {
                        $0.kind != "message"
                    })) { item in
                        SessionTranscriptItemView(item: item, store: store, sessionAgent: sessionAgent,
                                                  onChoose: handleReply)
                            .id(item.id)
                    }
                    if let panels { SessionPanelCards(sessionID: route.id, model: panels) }
                    SessionTranscriptStatus(stream: stream,
                                            isDirect: route.id == SessionGrouping.directSessionID)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xs)
            }
            .keepsThreadPosition(store.threadState(for: route.id), restore: route.focusedMessage == nil) {
                stream.readerScrolledAway()
            }
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("session-transcript")
            .coordinateSpace(name: "transcript")
            .simultaneousGesture(threadReaderGesture(stream))
            .onChange(of: layout.historyTarget(route.focusedMessage), initial: true) { _, target in
                guard let target, focusedHistoryMessage != target else { return }
                focusedHistoryMessage = target
                stream.readerScrolledAway()
                proxy.scrollTo(target, anchor: .center)
            }
            .onChange(of: sentNoteID) { _, id in
                if let id { proxy.scrollTo(id, anchor: .bottom) }
            }
            .onChange(of: jumpToLatestRequest) { _, _ in
                store.threadState(for: route.id).readingOffset = 0
                proxy.scrollTo("conversation-start", anchor: .top)
            }
            .onChange(of: stream.events) { previous, _ in
                if !previous.isEmpty, stream.isFollowingLive, layout.needsYou.isEmpty { proxy.scrollTo("conversation-start", anchor: .top) }
            }
        }
    }

    private var transcriptEvents: [SessionEvent] {
        stream.usesHistory ? SessionHistoryTranscript.events(sessionID: route.id, messages: store.history)
            : stream.events
    }

    private var sessionAgent: String? {
        guard route.id != SessionGrouping.directSessionID else { return nil }
        // The shared inventory is usually loaded before a session opens, so cards do not gain or
        // lose sender rows when this session's own facts arrive.
        return facts.session(for: route.id)?.agentName ?? inventory.first { $0.id == route.id }?.agentName
            ?? SessionGrouping.groupBySession(store.history).first { $0.id == route.id }?.agentName
    }

    private var jumpToLiveButton: some View {
        JumpToLiveButton(pending: stream.pendingWhileLocked) {
            stream.jumpToLive()
            jumpToLatestRequest += 1
        }
    }

    private func handleReply(_ choice: String, to id: MessageID) {
        Task {
            if let note = await store.replyWithFeedback(choice, to: id) { actionNote = note }
        }
    }
}
