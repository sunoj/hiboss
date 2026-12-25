// Account-scoped reading position and unsent input for one conversation.
// The same state follows the thread between the compact stack and the wide detail.

import HibossKit
import SwiftUI

@MainActor
final class SessionThreadState: ObservableObject {
    @Published var replyDraft = SessionReplyDraft()
    var eligibleTargets: [SessionReplyTarget] = []
    @Published var choseNote = false
    @Published var noteText = "" { didSet { commands.textChanged(to: noteText) } }
    @Published var images: [SessionNoteUpload] = []
    @Published var sending = false
    @Published var sendError: String?
    var attempt: (body: String, images: [SessionNoteUpload], key: String)?
    @Published var commands = SessionCommandMenu()
    var readingOffset: CGFloat?

    var isEditing: Bool {
        !replyDraft.text.isEmpty || !noteText.isEmpty || !images.isEmpty
    }
}

@available(iOS 18, *)
private struct ThreadScrollRestoration: ViewModifier {
    let thread: SessionThreadState
    let restore: Bool
    let initialEdge: UnitPoint
    let liveStream: SessionStreamStore?
    let didRestore: () -> Void
    @State private var position = ScrollPosition()
    @State private var userScrolling = false

    private struct ReadingPosition: Equatable {
        let offset: CGFloat
        let atBottom: Bool
    }

    func body(content: Content) -> some View {
        content
            .defaultScrollAnchor(initialEdge, for: .initialOffset)
            .scrollPosition($position)
            .onAppear {
                if restore, let offset = thread.readingOffset {
                    position.scrollTo(y: offset)
                    didRestore()
                }
            }
            .onScrollPhaseChange { _, phase in
                userScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: ReadingPosition.self) { geometry in
                ReadingPosition(offset: max(0, geometry.contentOffset.y + geometry.contentInsets.top),
                                atBottom: geometry.visibleRect.maxY >= geometry.contentSize.height - 8)
            } action: { previous, current in
                guard userScrolling else { return }
                if let liveStream {
                    if current.atBottom, current.offset > previous.offset, !liveStream.isFollowingLive {
                        liveStream.jumpToLive()
                    }
                    thread.readingOffset = liveStream.isFollowingLive ? nil : current.offset
                } else {
                    thread.readingOffset = current.offset > 0 ? current.offset : nil
                }
            }
    }
}

extension View {
    @ViewBuilder func keepsThreadPosition(_ thread: SessionThreadState, restore: Bool,
                                          initialEdge: UnitPoint = .top, liveStream: SessionStreamStore? = nil,
                                          didRestore: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            modifier(ThreadScrollRestoration(thread: thread, restore: restore, initialEdge: initialEdge,
                                             liveStream: liveStream, didRestore: didRestore))
        } else { defaultScrollAnchor(initialEdge) }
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
