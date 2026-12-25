// Session transcript: live events or cached history, with scroll lock and in-place decisions.
// Uses SessionStreamStore, InboxStore and native navigation.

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
    @Environment(\.agentAvatars) private var agentAvatars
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
        let events = transcriptEvents
        let messages = SessionThreadMessages.messages(sessionID: route.id, history: store.history,
                                                      events: events, requiredInputs: store.requiredInputs)
        let layout = SessionThreads(messages: messages, notes: notes, events: stream.usesHistory ? [] : events,
                                    keepsTimedOutTickets: true) {
            store.answerability(for: $0, now: .distantPast) == .open
        }
        let primaryDecision = layout.needsYou.first { store.answerability(for: $0.id) == .open }?.id
        return VStack(spacing: 0) {
            if isBotChannel {
                BotChannelView(route: route, messages: messages, jumpRequest: jumpToLatestRequest,
                               stream: stream, store: store)
                    .frame(maxWidth: ReadableWidth.maximum).frame(maxWidth: .infinity)
            } else if let panels { // the session's own cards: a strip above, or a column when wide
                SessionCardsPlacement(panels: panels, sessionID: route.id, facts: facts) { thread(layout, messages, primaryDecision) }
                    .id(route.id)
            } else {
                thread(layout, messages, primaryDecision)
            }
        }
        .background((colorScheme == .dark ? Color.black : Theme.paper).ignoresSafeArea())
        .navigationTitle(Text(verbatim: threadTitle))
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabsInPhoneThread()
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
                .hidesTabsInPhoneThread()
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
            SessionTitleButton(title: threadTitle, project: titleProject,
                               isBot: isBotChannel, agentName: sessionAgent) { showsDetails = true }
        }
        SessionConnectionItem(stream: stream, retriesFailures: store.isReady, visible: showsConnectionIndicator)
        if showsJumpToLive {
            ToolbarItem(placement: .topBarTrailing) { jumpToLiveButton }
        }
    }

    private func thread(_ layout: SessionThreads, _ messages: [HistoryMessage], _ primaryDecision: MessageID?) -> some View {
        VStack(spacing: 0) {
            SessionThreadStatus(session: facts.session(for: route.id), agent: sessionAgent,
                                hasDecision: primaryDecision != nil)
                .padding(.horizontal, Space.m)
            content(layout: layout)
            composer(messages: messages, primaryDecision: primaryDecision, isIntegration: isBotChannel)
        }
        .frame(maxWidth: ReadableWidth.maximum).frame(maxWidth: .infinity)
    }

    private func composer(messages: [HistoryMessage], primaryDecision: MessageID?, isIntegration: Bool) -> some View {
        SessionReplyComposer(targets: SessionReplyTarget.eligible(events: transcriptEvents, store: store,
                                                                  messages: messages),
                             primaryDecision: primaryDecision, store: store, thread: store.threadState(for: route.id),
                             sessionID: route.id, isIntegration: isIntegration, canCreateNotes: canCreateNotes,
                             onNoteSent: { note in
                                 notes.removeAll { $0.id == note.id }
                                 notes.append(note)
                                 sentNoteID = note.id
                                 Task { await refreshNotes() }
                             }, onCommandSent: {
                                 jumpToLatestRequest += 1
                                 Task { await stream.refresh() }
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
        observedTranscript.modifier(SessionComposerInsets(enabled: canCreateNotes && !isBotChannel
                                                          && store.replyConfirmation == nil))
        .modifier(SessionReadTracking(inbox: store, sessionID: route.id, events: transcriptEvents))
        .modifier(SessionTranscriptAlerts(stream: stream, actionNote: $actionNote))
    }

    @ViewBuilder private func content(layout: SessionThreads) -> some View {
        if layout.rows.isEmpty && transcriptEvents.isEmpty && !stream.usesHistory {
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
                transcriptRows(layout).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                    followLatest(layout, proxy)
                }
            }
            .keepsThreadPosition(store.threadState(for: route.id), restore: route.focusedMessage == nil,
                                 initialEdge: layout.needsYou.isEmpty ? .bottom : .top,
                                 liveStream: stream) {
                stream.readerScrolledAway()
            }
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("session-transcript")
            .simultaneousGesture(threadReaderGesture(stream))
            .onChange(of: layout.historyTarget(route.focusedMessage), initial: true) { _, target in
                guard let target, focusedHistoryMessage != target else { return }
                focusedHistoryMessage = target
                stream.readerScrolledAway()
                proxy.scrollTo(target, anchor: .center)
            }
            .onChange(of: sentNoteID) { _, id in
                if let id {
                    stream.jumpToLive()
                    store.threadState(for: route.id).readingOffset = nil
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
            .onChange(of: jumpToLatestRequest) { _, _ in
                store.threadState(for: route.id).readingOffset = nil
                proxy.scrollTo("conversation-end", anchor: .bottom)
            }
            .onChange(of: layout.latestID, initial: true) { _, _ in followLatest(layout, proxy) }
        }
    }
    private func followLatest(_ layout: SessionThreads, _ proxy: ScrollViewProxy) {
        guard stream.isFollowingLive, layout.needsYou.isEmpty || jumpToLatestRequest > 0,
              store.threadState(for: route.id).readingOffset == nil,
              route.focusedMessage == nil || jumpToLatestRequest > 0 else { return }
        proxy.scrollTo("conversation-end", anchor: .bottom)
    }
    private func transcriptRows(_ layout: SessionThreads) -> some View {
        VStack(spacing: 0) {
            if stream.hasEarlier { SessionEarlierEvents(stream: stream) }
            SessionConversation(presentation: layout, store: store, sessionAgent: sessionAgent,
                                onChoose: handleReply, onExpand: { selectedReplyID = $0 },
                                focusedMessage: route.focusedMessage, notes: notes,
                                notesAPI: store.api as? any SessionNotesServing)
            if let notesError {
                Text(verbatim: notesError).font(.footnote).foregroundStyle(Theme.ink2)
                RetryButton { await refreshNotes() }
            }
            SessionTranscriptStatus(stream: stream, isDirect: route.id == SessionGrouping.directSessionID)
            Color.clear.frame(height: 1).id("conversation-end")
        }.padding(.horizontal, Space.m).padding(.vertical, Space.xs)
    }
    private var transcriptEvents: [SessionEvent] {
        stream.usesHistory ? SessionHistoryTranscript.events(sessionID: route.id, messages: store.history)
            : stream.events
    }

    /// An integration (webhook bot) session opens BotChannelView and wears the bot's avatar.
    private var isBotChannel: Bool {
        BotChannelRoute.isIntegration(agent: sessionAgent, agents: agentAvatars, events: transcriptEvents,
                                      messages: store.history.filter { SessionGrouping.sessionKey(for: $0) == route.id })
    }

    private var sessionAgent: String? {
        guard route.id != SessionGrouping.directSessionID else { return nil }
        // The shared inventory is usually loaded before a session opens, so cards do not gain or
        // lose sender rows when this session's own facts arrive.
        return facts.session(for: route.id)?.agentName ?? inventory.first { $0.id == route.id }?.agentName
            ?? SessionGrouping.groupBySession(store.history).first { $0.id == route.id }?.agentName
    }
    private var jumpToLiveButton: some View {
        JumpToLiveButton(pending: stream.pendingWhileLocked, newestAtTop: isBotChannel) {
            stream.jumpToLive()
            jumpToLatestRequest += 1
        }
    }

    private func handleReply(_ choice: String, to id: MessageID) {
        Task { if let note = await store.replyWithFeedback(choice, to: id) { actionNote = note } }
    }
}
