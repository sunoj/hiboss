// Session thread: header and the session's messages in one plain scroll surface like Today.
// Exports: SessionThreadView; no search, filter, title or toolbar items of its own.
// A long conversation draws its newest messages in full (SessionThreadWindow) instead of a lazy
// stack, whose estimated row heights put the bottom anchor past the real end and left it blank.
// Dependencies: SwiftUI, HibossKit, SessionHeader, HistoryThreadRow, SessionThreadWindow, SessionContext.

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
    /// Where the drawn conversation starts, fixed when the session's thread opens.
    @State private var window: SessionThreadWindow?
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
        let window = self.window.flatMap { $0.session == context.id ? $0 : nil }
            ?? .opening(context.id, cards: presentation.conversation)
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SessionHeader(context: context)
                    rows(threads: threads, presentation: presentation, window: window, reader: reader)
                    endMarker(session: context.id)
                }
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .openingEdge(opening.known && atEnd ? .bottom : .top)
            // The opening edge is decided once the open decisions are known, which can be after
            // the first layout. Keyed without `atEnd`: answering the last pinned decision does
            // not jump to the end.
            .task(id: opening) {
                guard opening.known, atEnd else { return }
                await Task.yield()
                reader.scrollTo(SessionThreadEnd.id, anchor: .bottom)
            }
            .onChange(of: SessionThreadEnd.signature(threads)) {
                guard presentation.needsYou.isEmpty, followingSession == context.id else { return }
                reader.scrollTo(SessionThreadEnd.id, anchor: .bottom)
            }
            .onChange(of: opening, initial: true) {
                guard opening.known, self.window?.session != context.id else { return }
                self.window = .opening(context.id, cards: presentation.conversation)
            }
            .id(context.id)
            .layoutProbe("session.thread")
            .accessibilityIdentifier("session.thread")
        }
    }

    /// Follows new messages only while the end is in the viewport. A plain stack keeps every row,
    /// so appearing and disappearing say nothing about scrolling; the scroll geometry does.
    private func endMarker(session: String) -> some View {
        Color.clear.frame(height: 1).id(SessionThreadEnd.id)
            .onGeometryChange(for: Bool.self) { geometry in
                guard let viewport = geometry.bounds(of: .scrollView) else { return false }
                return viewport.insetBy(dx: 0, dy: -8)
                    .intersects(CGRect(x: 0, y: 0, width: max(geometry.size.width, 1), height: 1))
            } action: { visible in
                if visible { followingSession = session }
                else if followingSession == session { followingSession = nil }
            }
    }

    @ViewBuilder
    private func rows(threads: [MessageThread], presentation: SessionThreadLogic,
                      window: SessionThreadWindow, reader: ScrollViewProxy) -> some View {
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
            conversation(presentation: presentation, window: window, reader: reader)
        }
    }

    @ViewBuilder
    private func conversation(presentation: SessionThreadLogic, window: SessionThreadWindow,
                              reader: ScrollViewProxy) -> some View {
        let drawn = window.cards(presentation.conversation)
        if drawn.hidden > 0 {
            Button(L("Show \(drawn.hidden) earlier messages")) {
                self.window = window.earlier(in: presentation.conversation)
            }
            .buttonStyle(.link)
            .padding(.vertical, 6)
            .layoutProbe("session.thread.earlier")
        }
        ForEach(presentation.days(drawn.shown)) { day in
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
