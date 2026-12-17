// Session thread: header and the session's messages in one plain scroll surface like Today.
// Exports: SessionThreadView; no search, filter, title or toolbar items of its own.
// Dependencies: SwiftUI, HibossKit, SessionHeader, HistoryThreadRow, and SessionContext.

import HibossKit
import SwiftUI

struct SessionThreadView: View {
    let context: SessionContext
    @ObservedObject var flow: OptionFlowStore
    @ObservedObject var reply: AttentionReplyState
    let connection: ConnectionState
    let onChoose: (String, MessageID) async -> ReplyFeedback?
    @State private var expandedMessages: Set<MessageID> = []
    /// The session whose conversation end is on screen; a new message there keeps it in view.
    /// Keyed by session because after a switch the previous session's end can report leaving
    /// the screen after the new one reports arriving.
    @State private var followingSession: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let threads = HistoryMessageLogic.scopedThreads(snapshot: context.snapshot, scope: .session(context.id))
        let presentation = SessionThreadLogic(threads: threads,
            answerability: context.snapshot.answerability, now: context.snapshot.now)
        // Whether anything needs the boss is known only once the open decisions have loaded;
        // until then the thread stays at its top, where a decision would be pinned.
        let opening = SessionThreadOpening(session: context.id,
            known: context.snapshot.answerability.isLoaded && !threads.isEmpty)
        let atEnd = presentation.needsYou.isEmpty
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    SessionHeader(context: context)
                    rows(threads: threads, presentation: presentation, reader: reader)
                    endMarker(session: context.id)
                }
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .openingEdge(opening.known && atEnd ? .bottom : .top)
            // A lazy stack estimates rows it has not drawn, so a bottom anchor can land past the
            // real end. Scrolling to the end's identity draws the rows that reach it.
            // Keyed without `atEnd`: answering the last pinned decision does not jump to the end.
            .task(id: opening) {
                guard opening.known, atEnd else { return }
                await Task.yield()
                reader.scrollTo(SessionThreadEnd.id, anchor: .bottom)
            }
            .onChange(of: SessionThreadEnd.signature(threads)) {
                guard presentation.needsYou.isEmpty, followingSession == context.id else { return }
                reader.scrollTo(SessionThreadEnd.id, anchor: .bottom)
            }
            .id(context.id)
            .accessibilityIdentifier("session.thread")
        }
    }

    private func endMarker(session: String) -> some View {
        Color.clear.frame(height: 1).id(SessionThreadEnd.id)
            .onAppear { followingSession = session }
            .onDisappear { if followingSession == session { followingSession = nil } }
    }

    @ViewBuilder
    private func rows(threads: [MessageThread], presentation: SessionThreadLogic,
                      reader: ScrollViewProxy) -> some View {
        if threads.isEmpty, flow.historyState == .loading, flow.historyLoadedAt == nil {
            ProgressView(L("Loading messages…")).padding(24).frame(maxWidth: .infinity)
        } else if threads.isEmpty {
            ContentUnavailableView(L("No Messages"), systemImage: "tray",
                description: Text(L("Agent messages will appear here.")))
                .padding(.vertical, 24)
        } else {
            if !presentation.needsYou.isEmpty {
                Text(L("Needs you")).font(.headline).padding(.top, 10)
                ForEach(presentation.needsYou) { thread in
                    row(thread, pinned: true, reader: reader)
                    SessionThreadEntries(root: thread.message, entries: thread.entries)
                    Divider().padding(.top, 20)
                }
            }
            Text(L("Conversation")).font(.headline).padding(.top, 10).padding(.bottom, 8)
            conversation(presentation: presentation, reader: reader)
        }
    }

    @ViewBuilder
    private func conversation(presentation: SessionThreadLogic, reader: ScrollViewProxy) -> some View {
        ForEach(presentation.days()) { day in
            Text(SessionThreadLogic.dayTitle(day.id, now: context.snapshot.now))
                .font(.subheadline).foregroundStyle(.secondary).padding(.top, 12)
            ForEach(day.cards) { card in
                if let root = card.threads.first {
                    if !card.isContinuation { row(root, reader: reader) }
                    SessionThreadEntries(root: root.message,
                        entries: card.threads.dropFirst().map(\.message) + card.entries,
                        isContinuation: card.isContinuation)
                    Divider().padding(.top, card.isContinuation ? 12 : 20)
                }
            }
        }
    }

    /// A pinned row and its Conversation row are different views: when a decision is answered
    /// it moves between the sections, and a shared identity kept the pinned card on screen.
    private func row(_ thread: MessageThread, pinned: Bool = false,
                     reader: ScrollViewProxy) -> some View {
        let identity = SessionRowID(thread: thread.id, pinned: pinned)
        return HistoryThreadRow(thread: thread,
            decision: context.decisions.first { $0.id == thread.id }, usesV4: true,
            isSessionRow: true,
            answerability: SessionThreadLogic.answerability(
                for: thread, from: context.snapshot.answerability),
            reply: reply, isExpanded: Binding(
                get: { expandedMessages.contains(thread.id) },
                set: { expanded in
                    if expanded { expandedMessages.insert(thread.id) }
                    else { expandedMessages.remove(thread.id) }
                }), isSearching: false,
            onCollapse: {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                    reader.scrollTo(identity, anchor: .top)
                }
            }, onChoose: { choice in await onChoose(choice, thread.id) })
            .id(identity)
    }
}

/// When a session thread decides where it opens: on the session, once its open decisions are known.
private struct SessionThreadOpening: Hashable {
    let session: String
    let known: Bool
}

/// Scroll and view identity of one session row, distinct per section.
struct SessionRowID: Hashable {
    let thread: MessageID
    let pinned: Bool
}

/// The end of a session thread: its scroll identity and what changes when a message arrives.
enum SessionThreadEnd {
    static let id = "session.thread.end"

    /// Threads and their entries only grow when a message arrives, whichever end it joins.
    static func signature(_ threads: [MessageThread]) -> [Int] {
        [threads.count, threads.reduce(0) { $0 + $1.entries.count }]
    }
}

private extension View {
    /// Places the first offset only: re-anchoring on every size change of a lazy stack follows
    /// estimated heights. macOS 14 has only the all-roles form, corrected by the scroll to the end.
    @ViewBuilder func openingEdge(_ edge: UnitPoint) -> some View {
        if #available(macOS 15, *) {
            defaultScrollAnchor(edge, for: .initialOffset)
        } else {
            defaultScrollAnchor(edge)
        }
    }
}
