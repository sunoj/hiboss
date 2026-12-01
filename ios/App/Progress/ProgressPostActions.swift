// Post-detail navigation and role-aware deletion. The server rechecks the caller on delete.
// Depends on the existing progress and boss identity APIs.

import HibossKit
import SwiftUI

protocol ProgressRoleServing: ProgressServing {
    func fetchBossIdentity() async throws -> BossIdentity
}

extension HibossAPI: ProgressRoleServing {}

struct ProgressPostActions: ViewModifier {
    let post: ProgressPost
    @ObservedObject var store: ProgressFeedStore
    let openSession: (SessionRoute) -> Void
    @State private var confirming = false
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .toolbar {
                if let id = post.sessionId, !id.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Open session", systemImage: "bubble.left.and.bubble.right") {
                            openSession(SessionRoute(id: id, label: post.project))
                        }
                        .accessibilityIdentifier("progress-open-session")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
            }
            .toolbarTitleMenu {
                if store.canDelete {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirming = true }
                        .disabled(store.deletingIDs.contains(post.id))
                }
            }
            .confirmationDialog("Delete post?", isPresented: $confirming) {
                Button("Delete", role: .destructive) { Task { failure = await store.remove(post.id) } }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't delete post", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK") { failure = nil }
            } message: {
                if let failure { Text(verbatim: failure) }
            }
    }
}
