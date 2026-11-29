// Account-scoped reading position and unsent input for one conversation.
// The same state follows the thread between the compact stack and the wide detail.

import HibossKit
import SwiftUI

@MainActor
final class SessionThreadState: ObservableObject {
    @Published var replyDraft = SessionReplyDraft()
    var eligibleTargets: [SessionReplyTarget] = []
    @Published var choseNote = false
    @Published var noteText = ""
    @Published var images: [SessionNoteUpload] = []
    @Published var sending = false
    @Published var sendError: String?
    var attempt: (body: String, images: [SessionNoteUpload], key: String)?
    var readingOffset: CGFloat = 0

    var isEditing: Bool {
        !replyDraft.text.isEmpty || !noteText.isEmpty || !images.isEmpty
    }
}

@available(iOS 18, *)
private struct ThreadScrollRestoration: ViewModifier {
    let thread: SessionThreadState
    let restore: Bool
    let didRestore: () -> Void
    @State private var position = ScrollPosition(edge: .top)
    @State private var userScrolling = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onAppear {
                if restore && thread.readingOffset > 0 {
                    position.scrollTo(y: thread.readingOffset)
                    didRestore()
                }
            }
            .onScrollPhaseChange { _, phase in
                userScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                if userScrolling { thread.readingOffset = offset }
            }
    }
}

extension View {
    @ViewBuilder func keepsThreadPosition(_ thread: SessionThreadState, restore: Bool,
                                          didRestore: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            modifier(ThreadScrollRestoration(thread: thread, restore: restore, didRestore: didRestore))
        } else { self }
    }
}

@MainActor
func threadReaderGesture(_ stream: SessionStreamStore) -> some Gesture {
    DragGesture(minimumDistance: 8).onChanged { value in
        if value.translation.height > 12 { stream.readerScrolledAway() }
    }
}


struct ThreadAttachmentRequest: Identifiable {
    let sessionID: String
    let target: SessionReplyTarget
    var id: MessageID { target.id }
}

struct ThreadAttachmentPicker: ViewModifier {
    @ObservedObject var store: InboxStore

    func body(content: Content) -> some View {
        content
            .sheet(item: $store.threadAttachment) { request in
                NavigationStack {
                    BoxListView(api: isDemoMode ? DemoBoxAPI.shared : store.api as? any BoxServing) { item in
                        attach(item, to: request)
                    }
                    .navigationTitle("Attach from Box")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { store.threadAttachment = nil }
                                .accessibilityIdentifier("thread-attachment-cancel")
                        }
                    }
                }
            }
            .closesOnRouteTakeover { store.threadAttachment = nil }
    }

    private func attach(_ item: BoxItem, to request: ThreadAttachmentRequest) {
        defer { store.threadAttachment = nil }
        let thread = store.threadState(for: request.sessionID)
        guard let eligible = thread.eligibleTargets.first(where: { $0.id == request.id }),
              thread.replyDraft.pinned.map({ $0.id == eligible.id }) ?? true,
              !store.replyGate.locksControls(for: eligible.id) else { return }
        let reference = [item.boxTitle, item.url, "box:\(item.id)"].compactMap { $0 }.joined(separator: " · ")
        let existing = thread.replyDraft.text
        thread.replyDraft.update(existing + (existing.isEmpty ? "" : "\n") + reference, targets: [eligible])
    }
}
