// Account-scoped reading position and unsent input for one conversation.
// The same state follows the thread between the compact stack and the wide detail.

import HibossKit
import SwiftUI

@MainActor
final class SessionThreadState: ObservableObject {
    @Published var replyDraft = SessionReplyDraft()
    @Published var attachmentTarget: SessionReplyTarget?
    @Published var choseNote = false
    @Published var noteText = ""
    @Published var images: [SessionNoteUpload] = []
    @Published var sending = false
    @Published var sendError: String?
    var attempt: (body: String, images: [SessionNoteUpload], key: String)?
    var readingOffset: CGFloat = 0

    var isEditing: Bool {
        !replyDraft.text.isEmpty || attachmentTarget != nil || !noteText.isEmpty || !images.isEmpty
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
