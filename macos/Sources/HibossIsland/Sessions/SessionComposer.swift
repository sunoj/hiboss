// Persistent native session field: replies to the newest agent message, or sends a signed command.
// Exports: SessionComposer; shares reply drafts and retry feedback with History.
// Dependencies: SwiftUI, HibossKit, SessionContext, AttentionReplyState, SessionReplyTarget,
// SessionCommandDraft and SessionCommandList.

import HibossKit
import SwiftUI

struct SessionComposer: View {
    let context: SessionContext
    @ObservedObject var reply: AttentionReplyState
    /// Nil where commands cannot be sent, such as previews.
    var commands: (any SessionCommandsServing)?
    var onCommandSent: () -> Void = {}
    let onChoose: (String, MessageID) async -> ReplyFeedback?
    @State private var target = SessionReplyTarget()
    @State private var picker = SessionCommandPicker()
    @FocusState private var isFocused: Bool

    private var message: HistoryMessage? { target.message(in: context) }
    private var draftID: MessageID? { target.pinnedID ?? message?.id }
    private var command: SessionCommandDraft { reply.commandDrafts[context.id] ?? .init() }
    private var offered: [SessionCommand] { command.menu.offered }

    private var text: String {
        command.text.isEmpty ? draftID.flatMap { reply.drafts[$0] } ?? "" : command.text
    }

    private var route: SessionComposerRoute {
        command.route(showing: text, hasTarget: message != nil)
    }

    private var suggestions: [SessionCommand] {
        isSubmitting || command.text.isEmpty ? [] : picker.visible(command.menu.suggestions(for: text), for: text)
    }

    private var isSubmitting: Bool {
        command.isSending || (draftID.map { reply.submitting.contains($0) } ?? false)
    }

    /// Without a message to reply to, the field still takes a command. A reply draft whose target
    /// closed stays read-only until it is discarded or retargeted.
    private var isEditable: Bool {
        !isSubmitting && (message != nil || !command.text.isEmpty
            || (target.pinnedID == nil && !offered.isEmpty))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption).font(.caption).foregroundStyle(TodayStyle.secondary)
                .accessibilityIdentifier("session.replyTarget")
            editor
            feedback
            if message == nil, target.pinnedID != nil, !route.isCommand {
                Button(L("Discard")) { discard() }
                    .disabled(isSubmitting).accessibilityIdentifier("session.discard")
            }
            if !route.isCommand, let newer = target.newerMessage(in: context) {
                Button(L("Reply to the newer message")) { retarget(to: newer) }
                    .disabled(isSubmitting)
                    .accessibilityIdentifier("session.replyNewer")
            }
        }
        .padding(12).background(TodayStyle.surface)
        .overlay(alignment: .top) {
            // Bottom-aligned to a line at the composer's top edge, so the list grows upwards.
            Color.clear.frame(height: 0).overlay(alignment: .bottomLeading) { suggestionList }
        }
        .accessibilityIdentifier("session.composer")
        .onAppear {
            if !command.text.isEmpty { target = SessionReplyTarget(pinnedID: command.target) }
            if let message { pin(to: message) }
        }
        .onChange(of: reply.drafts) {
            if command.text.isEmpty { target.clearIfEmpty(drafts: reply.drafts) }
        }
        .onChange(of: message?.id) {
            // Text typed before any message arrived must not follow later ones.
            if let message, target.pinnedID == nil { pin(to: message) }
        }
        .onChange(of: text) {
            picker.textChanged(to: text)
            if text.isEmpty { target.clearIfEmpty(drafts: reply.drafts) }
            // Not `.task(id:)`: the next keystroke would cancel the request.
            if text == "/" { Task { await loadCommands() } }
        }
        .task { await loadCommands() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The first read may have failed, or the agent registered its commands since.
            if offered.isEmpty { Task { await loadCommands() } }
        }
    }

    private var caption: String {
        if route.isCommand { return L("Command for this session") }
        if let message { return context.replyTargetLabel(for: message) }
        if target.pinnedID != nil, context.snapshot.answerability.isLoaded {
            return L("This draft's target is unavailable. Discard it or reply to a newer message.")
        }
        if route == .empty, !offered.isEmpty { return L("Type / to run a command in this session.") }
        if !context.snapshot.answerability.isLoaded { return L("Checking…") }
        return L("No eligible agent message to reply to in this session.")
    }

    private var editor: some View {
        HStack(alignment: .bottom) {
            if !offered.isEmpty {
                SessionCommandButton(commands: offered, onChoose: choose).disabled(isSubmitting)
            }
            TextField(offered.isEmpty ? L("Reply to session…") : L("Reply, or type / for commands…"),
                      text: Binding(get: { text }, set: edit), axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...3).disabled(!isEditable)
                .focused($isFocused)
                .onKeyPress(keys: [.upArrow, .downArrow, .return, .tab, .escape], phases: [.down, .repeat],
                            action: press)
                .accessibilityIdentifier("session.reply")
            if isSubmitting { ProgressView().controlSize(.small) }
            if message != nil || !offered.isEmpty || !command.text.isEmpty {
                Button(route.isCommand ? L("Send command") : L("Send reply"), action: send)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(isSubmitting || !route.canSend)
                    .accessibilityIdentifier("session.send")
            }
        }
    }

    @ViewBuilder private var feedback: some View {
        if let error = command.error {
            Text(verbatim: error).font(.callout).foregroundStyle(TodayStyle.signal)
                .accessibilityIdentifier("session.commandError")
        } else if case .needsInput(let invocation) = route, let hint = invocation.command.input?.hint {
            Text(verbatim: hint).font(.caption).foregroundStyle(TodayStyle.secondary)
                .accessibilityIdentifier("session.commandHint")
        } else if route == .reply(looksLikeCommand: true) {
            Text(L("Not a command of this session. It will be sent as a reply."))
                .font(.caption).foregroundStyle(TodayStyle.secondary)
                .accessibilityIdentifier("session.commandUnknown")
        }
        if !route.isCommand, let message, let error = reply.errors[message.id] {
            Text(error.text).font(.callout).foregroundStyle(TodayStyle.signal)
        }
    }

    /// Floats above the composer, so opening it does not move the conversation.
    @ViewBuilder private var suggestionList: some View {
        let matches = suggestions
        if !matches.isEmpty {
            SessionCommandList(commands: matches, highlighted: min(picker.index, matches.count - 1),
                               onHighlight: { picker.highlight($0) }, onChoose: choose)
                .padding(.horizontal, 12)
        }
    }
}

private extension SessionComposer {
    func edit(_ text: String) {
        if text != self.text { store(text) }
    }

    func store(_ text: String) {
        reply.storeComposerText(text, sessionID: context.id, target: message?.id)
        if let message { target.edit(text, for: message) }
    }

    func press(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]),
              !SessionCommandPicker.isComposing else { return .ignored }
        switch picker.press(press.key, matches: suggestions, text: text) {
        case .ignored: return .ignored
        case .handled: return .handled
        case .choose(let command):
            // SwiftUI delivers key presses inside a view update, where publishing is not allowed.
            Task { choose(command) }
            return .handled
        }
    }

    /// Text already drafted becomes the command's arguments.
    func choose(_ command: SessionCommand) {
        let chosen = self.command.menu.text(choosing: command, over: text)
        if message == nil { target.discard(drafts: &reply.drafts) }
        // Even unchanged text is stored: a row's reply draft that reads the same becomes the command.
        store(chosen)
        picker.closedFor = chosen
        isFocused = true
    }

    func discard() {
        target.discard(drafts: &reply.drafts)
        reply.commandDrafts[context.id]?.text = ""
    }

    func retarget(to newer: HistoryMessage) {
        target.retarget(to: newer, drafts: &reply.drafts)
        if !command.text.isEmpty { pin(to: newer) }
    }

    /// Keeps the target while the field has text; command text also remembers it across reopening.
    func pin(to message: HistoryMessage) {
        target.edit(text, for: message)
        if !command.text.isEmpty { reply.commandDrafts[context.id]?.target = message.id }
    }

    func loadCommands() async {
        await reply.loadCommands(sessionID: context.id, service: commands)
    }

    func send() {
        let text = text
        switch route {
        case .command(let invocation):
            guard let commands else { return }
            Task {
                if await reply.send(invocation, sessionID: context.id, service: commands) { onCommandSent() }
            }
        case .reply:
            guard let message, context.snapshot.answerability.permitsReply(to: message) else { return }
            Task {
                guard await reply.send(text, for: message.id, using: onChoose),
                      command.text == text else { return }
                reply.commandDrafts[context.id]?.text = ""
            }
        case .empty, .needsInput, .choosing, .refused, .noTarget: return
        }
    }
}
