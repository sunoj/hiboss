// Bottom thread reply field with an explicit eligible target retained while drafting.
// Exports SessionReplyComposer; Box references remain visible in the editable reply.
// Dependencies: InboxStore reply receipts, BoxListView picker, and native text controls.

import HibossKit
import SwiftUI

struct SessionReplyComposer: View {
    let targets: [SessionReplyTarget]
    let primaryDecision: MessageID?
    @ObservedObject var store: InboxStore
    @ObservedObject var thread: SessionThreadState
    let sessionID: String
    /// An integration (webhook bot) refuses notes and replies, so it never gets a composer.
    var isIntegration = false
    let canCreateNotes: Bool
    let onNoteSent: (SessionNote) -> Void
    let onCommandSent: () -> Void
    @Binding var selectedReplyID: MessageID?
    private var noteMode: Bool {
        sessionID != SessionGrouping.directSessionID
            && (thread.choseNote || (store.requiredInputLoaded && selectedReply == nil && replyDraft.pinned == nil
                             && !targets.contains { $0.isDecision }))
    }
    private var replyDraft: SessionReplyDraft {
        get { thread.replyDraft }
        nonmutating set { thread.replyDraft = newValue }
    }
    @State private var note: String?
    @FocusState private var editing: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var selectedReply: SessionReplyTarget? {
        targets.first { $0.id == selectedReplyID }
    }

    private var target: SessionReplyTarget? {
        guard store.requiredInputLoaded else { return nil }
        return SessionReplyTarget.resolve(targets: targets, pinned: replyDraft.pinned?.id,
                                          selected: selectedReplyID, primary: primaryDecision,
                                          direct: sessionID == SessionGrouping.directSessionID)
    }
    private var submitting: Bool { target.map { store.replying[$0.id] != nil } ?? false }
    private var locksControls: Bool { target.map { store.replyGate.locksControls(for: $0.id) } ?? false }
    private var draft: Binding<String> {
        Binding(get: { replyDraft.text }, set: { replyDraft.update($0, targets: target.map { [$0] } ?? []) })
    }
    var body: some View {
        if canCreateNotes && !isIntegration {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if noteMode, let api = store.api as? any SessionNotesServing {
                    SessionNoteComposer(sessionID: sessionID, api: api, thread: thread, onSent: onNoteSent,
                                        onCommandSent: onCommandSent) { modePicker }
                } else {
                    replyControls
                }
            }
            .padding(.horizontal, Space.m).padding(.vertical, Space.xxs)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session-reply-composer")
            .onChange(of: selectedReplyID) { _, id in
                if id != nil { thread.choseNote = false }
            }
            .onChange(of: targets, initial: true) { thread.eligibleTargets = targets }
            .task(id: sessionID) { await thread.loadCommands(sessionID: sessionID, api: store.api as? any SessionCommandsServing) }
        }
    }

    private var replyControls: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if editing || !replyDraft.text.isEmpty
                || (target.map { store.replyGate.verificationTimedOut.contains($0.id) } ?? false) {
                targetLabel
            }
            if let newer = replyDraft.newer(in: targets) {
                Button("Reply to the newer message") {
                    selectedReplyID = newer.id
                    replyDraft.select(newer)
                }
                    .font(.footnote).frame(minHeight: ControlMetric.minTap).disabled(submitting)
            }
            if target == nil, replyDraft.pinned != nil {
                Button("Discard draft") { replyDraft = SessionReplyDraft() }
                    .frame(minHeight: ControlMetric.minTap)
            }
            if let note { Text(verbatim: note).font(.footnote).foregroundStyle(Theme.ink2) }
            replyRow
        }
    }

    private var replyRow: some View {
        HStack(alignment: .center, spacing: 4) {
            modePicker
            Button {
                if let target {
                    editing = false
                    store.threadAttachment = ThreadAttachmentRequest(sessionID: sessionID, target: target)
                }
            } label: {
                Image(systemName: "plus")
                    .frame(width: 36, height: 36)
                    .background(.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Attach from Box")
                .disabled(target == nil || locksControls)
            TextField("", text: draft, prompt: prompt, axis: .vertical)
                .lineLimit(editing ? 1...5 : 1...1).textFieldStyle(.plain)
                .frame(minHeight: 48)
                .focused($editing)
                .accessibilityLabel(targetLabelText)
                .accessibilityIdentifier("session-reply-draft")
                .disabled(target == nil || locksControls)
            Button(action: send) {
                Image(systemName: "arrow.up").opacity(submitting ? 0 : 1)
                    .frame(width: 36, height: 36)
                    .background(.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
                    .overlay { if submitting { DelayedProgressView() } }
            }.buttonStyle(.plain).foregroundStyle(Theme.ink)
                .accessibilityLabel("Send reply")
                .disabled(target == nil || locksControls
                          || replyDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .background(Theme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(.primary.opacity(0.09)) }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var prompt: Text {
        guard let target else { return targetLabelText }
        if target.isDecision && dynamicTypeSize.isAccessibilitySize { return Text(verbatim: target.text) }
        if target.isDecision || selectedReply != nil { return Text(verbatim: target.label) }
        return Text("Reply to session…")
    }

    private var modePicker: some View {
        Menu {
            if sessionID != SessionGrouping.directSessionID {
                Button("Leave a note for session") {
                    thread.choseNote = true
                    selectedReplyID = nil
                }
            }
            SessionCommandMenuItems(thread: thread) { selectedReplyID = nil }
            ForEach(targets, id: \.id) { candidate in
                Button {
                    selectedReplyID = candidate.id
                    thread.choseNote = false
                    replyDraft.select(candidate)
                } label: { Text(verbatim: candidate.label) }
            }
        } label: {
            Image(systemName: noteMode ? "note.text" : "arrowshape.turn.up.left")
            .font(.footnote).lineLimit(1)
            .frame(minWidth: ControlMetric.minTap, minHeight: ControlMetric.minTap)
        }
        .accessibilityLabel(noteMode ? String(localized: "Leave a note for session")
                            : String(localized: "Choose reply target"))
        .accessibilityIdentifier("session-composer-mode")
    }

    private var targetLabel: some View {
        targetLabelText.font(.footnote).foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("session-reply-target")
    }

    private var targetLabelText: Text {
        if let target, store.replyGate.verificationTimedOut.contains(target.id) {
            return Text("This is taking longer than expected.")
        }
        if !store.requiredInputLoaded { return Text("Checking…") }
        if let target { return Text("Reply: \(target.text)") }
        if replyDraft.pinned != nil {
            return Text("This draft's target is unavailable. Discard it or choose a newer message.")
        }
        if selectedReplyID != nil, !targets.isEmpty {
            return Text("That decision was answered. Choose another to reply to.")
        }
        return Text("No eligible agent message. Resolved decisions cannot receive replies.")
    }

    private func send() {
        guard let target, !submitting else { return }
        let text = replyDraft.text
        Task {
            switch await store.reply(text, to: target.id, isDecision: target.isDecision) {
            case .sent:
                replyDraft = SessionReplyDraft()
                note = nil
            case .busy: break
            case .alreadyResolved: note = String(localized: "No longer open")
            case .failed:
                note = store.replyFeedback[target.id]
                    ?? String(localized: "Couldn't send your reply — check your connection.")
            }
        }
    }
}

/// A phone with side tabs has room below the thread. Keep the keyboard's own avoidance active.
struct SessionComposerInsets: ViewModifier {
    let enabled: Bool
    @State private var drawsRail = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        let compactRail = enabled && drawsRail && sizeClass == .compact
        content
            .padding(.bottom, compactRail ? Space.xs : 0)
            .ignoresSafeArea(.container, edges: compactRail ? .bottom : [])
            .measuresSideRail($drawsRail)
    }
}
