// Demo progress service for exercising the Progress tab without a server.
// Exports DemoProgressAPI; preserves fixture paging and local like behavior.
// Dependencies: HibossKit and DemoProgressFixtures.

import Foundation
import HibossKit

actor DemoProgressAPI: ProgressRoleServing {
    private var posts = DemoProgressFixtures.posts
    private let started = Date()

    /// `HIBOSS_DEMO_REFRESH_FAILS=1`: launch-time fetches succeed; any after five seconds fail.
    func progressFeed(project: String?, limit: Int, before: ProgressCursor?) async throws -> ProgressFeedPage
    {
        if Date().timeIntervalSince(started) > 5 { try await DemoDelay.wait("REFRESH") }
        try await DemoDelay.wait(before == nil ? "PROGRESS" : "PROGRESS_MORE")
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_REFRESH_FAILS"] == "1",
           Date().timeIntervalSince(started) > 5 {
            throw URLError(.notConnectedToInternet)
        }
        var posts = self.posts
        if let project { posts = posts.filter { $0.project == project } }
        if let before {
            posts = posts.filter {
                $0.createdAt < before.createdAt || ($0.createdAt == before.createdAt && $0.id < before.id)
            }
        }
        let heldPage =
            ProcessInfo.processInfo.environment["HIBOSS_DEMO_PROGRESS_MORE_DELAY_MS"]?.isEmpty == false
        let size = heldPage ? 1 : limit
        let page = Array(posts.prefix(size))
        let next =
            posts.count > size ? page.last.map { ProgressCursor(createdAt: $0.createdAt, id: $0.id) } : nil
        return ProgressFeedPage(posts: page, nextCursor: next)
    }

    func progressProjects() async throws -> [ProgressProject] {
        DemoProgressFixtures.projects
    }

    func fetchBossIdentity() -> BossIdentity { BossIdentity(id: "demo-boss", role: "manager") }

    func deleteProgressPost(id: String) { posts.removeAll { $0.id == id } }

    func likeProgressPost(id: String) async throws -> ProgressLikeState {
        try await DemoDelay.wait("LIKE")
        return applyLike(id: id, liked: true)
    }

    func unlikeProgressPost(id: String) async throws -> ProgressLikeState {
        applyLike(id: id, liked: false)
    }

    private func applyLike(id: String, liked: Bool) -> ProgressLikeState {
        guard let index = posts.firstIndex(where: { $0.id == id }) else {
            return ProgressLikeState(likeCount: 0, liked: liked)
        }
        let current = posts[index]
        let count = current.liked == liked
            ? current.likeCount
            : max(0, current.likeCount + (liked ? 1 : -1))
        posts[index] = current.withLike(count: count, liked: liked)
        return ProgressLikeState(likeCount: count, liked: liked)
    }
}
