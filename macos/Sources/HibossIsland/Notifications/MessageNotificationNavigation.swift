// Opens the main window by scene id and routes notification clicks into History.
// Exports: MessageNotificationNavigation and NotificationMessageDetail.
// Dependencies: SwiftUI, AppKit, HibossAPI targeted message lookup, and HistoryMessageDetail.

import AppKit
import HibossKit
import SwiftUI

struct NotificationMessageTarget: Identifiable {
    let id: MessageID
}

/// Opens the main window by scene id. `title` is the current destination, so a window
/// lookup by title fails; the SwiftUI opener reopens a closed window, also without a Dock icon.
@MainActor
final class MessageNotificationNavigation: ObservableObject {
    @Published var target: NotificationMessageTarget?
    private var openWindow: (@MainActor () -> Void)?
    private var opensWhenInstalled = false
    private let activate: () -> Void

    init(activate: @escaping () -> Void = { NSApp.activate(ignoringOtherApps: true) }) {
        self.activate = activate
    }

    /// Installs the scene-id opener. A request made before installation is replayed once,
    /// asynchronously, because installation happens while SwiftUI evaluates the app's commands.
    func install(_ opener: @escaping @MainActor () -> Void) {
        openWindow = opener
        guard opensWhenInstalled else { return }
        opensWhenInstalled = false
        Task { opener() }
    }

    func openMainWindow() {
        activate()
        guard let openWindow else {
            opensWhenInstalled = true
            return
        }
        openWindow()
    }

    func open(_ id: MessageID) {
        target = NotificationMessageTarget(id: id)
        openMainWindow()
    }
}

struct NotificationMessageDetail: View {
    let messageID: MessageID
    let settings: AppSettings
    @ObservedObject var reply: AttentionReplyState
    @ObservedObject var overview = OverviewStore()
    /// Sends a reply for a message id; nil means accepted, as in `OptionFlowStore.answer`.
    let onReply: (String, MessageID) async -> ReplyFeedback?
    @State private var detail: MessageDetail?
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let detail {
                let sheet = loadedDetail(detail.message, replies: detail.replies)
                let missing = sheet.needsDecisionRefresh
                sheet.task(id: missing) {
                    if missing { await refreshDecision(detail.message.id) }
                }
            } else if let errorMessage {
                ContentUnavailableView {
                    Label(L("History Unavailable"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button(L("Retry")) { Task { await load() } }
                    Button(L("Close")) { dismiss() }
                }
            } else {
                ProgressView(L("Loading messages…"))
            }
        }
        // A form ask (ranking, review) needs room for its rows and Submit without inner scrolling.
        .frame(minWidth: isForm ? 640 : 360, idealWidth: isForm ? 680 : nil,
               minHeight: isForm ? 620 : 320, idealHeight: isForm ? 720 : nil)
        .task(id: messageID) { await load() }
        // A form ask answered here shows "Answer sent", then the sheet closes.
        .environment(\.askFormDidAnswer, { dismiss() })
    }

    private var isForm: Bool { detail?.message.metadata?.form != nil }

    /// Replies go to the loaded message's own id, never the notification's requested id.
    func loadedDetail(_ message: HistoryMessage, replies: [HistoryMessage] = []) -> HistoryMessageDetail {
        let snapshot = overview.snapshot
        let current = MessageDetail(message: message, replies: replies).includingDecision(in: snapshot)
        var availability = snapshot.answerability
        let settled = current.hasRecordedDecision
        if settled { availability.closedIDs.insert(message.id) }
        return HistoryMessageDetail(message: current.message, reply: reply, answerability: availability,
            onChoose: { text in
                guard !settled else { return .alreadyResolved }
                return await overview.answer(text, for: message.id, message: message, using: onReply)
            }, replies: current.replies)
    }

    /// Required inputs can close before the reply reaches history. Refresh once on that transition.
    private func refreshDecision(_ id: MessageID) async {
        let generation = overview.identity.generation
        guard let config = try? settings.connectionConfig().get(),
              let updated = try? await MacMessageSigning.api(config).fetchMessage(id),
              !Task.isCancelled, generation == overview.identity.generation,
              detail?.message.id == id, updated.message.id == id else { return }
        detail = updated
    }

    private func load() async {
        detail = nil
        errorMessage = nil
        await settings.loadToken()
        do {
            let config = try settings.connectionConfig().get()
            let loaded = try await MacMessageSigning.api(config).fetchMessage(messageID)
            try Task.checkCancellation()
            detail = loaded
        } catch where Task.isCancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension MessageDetail {
    var hasRecordedDecision: Bool {
        message.isDecision && !message.options.isEmpty && (message.metadata?.isExpired == true
            || MessageNotificationStore.closedStatuses.contains(message.status)
            || replies.contains(where: message.isDirectAnswer))
    }

    /// A targeted response includes descendants. Only the question's own answer can settle it.
    func includingDecision(in snapshot: OverviewSnapshot) -> MessageDetail {
        guard message.isDecision, !message.options.isEmpty,
              !replies.contains(where: message.isDirectAnswer) else { return self }
        let answers = snapshot.history.filter(message.isDirectAnswer)
        let parent = snapshot.history.first {
            $0.id == message.id && !$0.options.isEmpty && ($0.metadata?.isExpired == true
                || MessageNotificationStore.closedStatuses.contains($0.status))
        }
        return MessageDetail(message: parent ?? message, replies: replies + answers)
    }
}
