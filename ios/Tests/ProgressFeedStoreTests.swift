// Progress feed store tests for cursor pagination serialization.
// Exports: ProgressFeedStoreTests covering refresh/loadMore ordering.
// Dependencies: XCTest, HiBoss app target, HibossKit ProgressServing.

import HibossKit
import SwiftUI
import XCTest
@testable import HiBoss

@MainActor
final class ProgressFeedStoreTests: XCTestCase {
    func testProgressDecodesLegacyAndAdditiveProjectIdentity() throws {
        for metadata in ["", #", "project_ref":{"id":"p","slug":"repo","display_name":"Repo"}"#] {
            let data = Data("""
            {"id":"post","project":"repo","agent_id":"a","body":"Done","created_at":"2026-09-12"\(metadata)}
            """.utf8)
            let post = try JSONDecoder().decode(ProgressPost.self, from: data)
            XCTAssertEqual(post.project, "repo")
            XCTAssertEqual(post.projectIdentity.id, metadata.isEmpty ? "repo" : "p")
        }
    }

    func testProjectFilterGroupsAgentsBySlugAndKeepsSessionOnlyProjects() {
        let rows = [ProgressProject(project: "repo", count: 2, lastPostAt: "2026-09-12", agentId: "a"),
            ProgressProject(project: "repo", count: 3, lastPostAt: nil, agentId: "b"),
            ProgressProject(project: "session-only", count: 0, lastPostAt: nil, agentId: "a")]
        let projects = ProgressFeedStore.groupProjects(rows)
        XCTAssertEqual(projects.map(\.slug), ["repo", "session-only"])
        XCTAssertEqual(projects.map(\.count), [5, 0])
        XCTAssertNil(projects.last?.lastPostAt)
    }

    func testProjectGroupingRetainsTheCanonicalAvatarIdentity() {
        let identity = ProjectIdentity(id: "project-id", slug: "repo", displayName: "Repository",
                                       avatarURL: URL(string: "https://example.com/avatar.png"))
        let rows = [ProgressProject(project: "repo", count: 2, lastPostAt: nil, agentId: "a"),
                    ProgressProject(project: "repo", count: 3, lastPostAt: nil, agentId: "b",
                                    projectRef: identity)]
        XCTAssertEqual(ProgressFeedStore.groupProjects(rows).first?.projectIdentity, identity)
    }

    func testLoadMoreWaitsForRefreshAndKeepsTheReturnedCursor() async {
        let api = DelayedProgressAPI()
        let store = ProgressFeedStore()
        store.start(api: api)

        let refresh = Task { @MainActor in await store.refresh() }
        try? await Task.sleep(for: .milliseconds(10))
        let loadMore = Task { @MainActor in await store.loadMore() }
        await refresh.value
        await loadMore.value

        XCTAssertEqual(store.posts.map(\.id), ["first", "second"])
        XCTAssertEqual(
            api.beforeCursors, [nil, ProgressCursor(createdAt: "2026-08-14T09:00:00Z", id: "first")])
    }

    func testToggleLikeIsOptimisticAndRollsBackOnFailure() async {
        let api = FailingLikeAPI()
        let store = ProgressFeedStore()
        store.start(api: api)
        await store.refresh()

        let task = Task { @MainActor in await store.toggleLike(id: "first") }
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(store.posts[0].liked)
        XCTAssertEqual(store.posts[0].likeCount, 1)
        XCTAssertTrue(store.likingIDs.contains("first"))
        await store.toggleLike(id: "first")
        XCTAssertEqual(api.likeCalls, 1, "The active control must not admit a second write")

        await task.value

        XCTAssertFalse(store.posts[0].liked)
        XCTAssertEqual(store.posts[0].likeCount, 0)
        XCTAssertEqual(api.likeCalls, 1)
        XCTAssertFalse(store.likingIDs.contains("first"))
        XCTAssertNotNil(store.likeErrors["first"], "A failed optimistic action needs visible feedback")
    }

    func testUnreadDotStaysOffAtBaselineLightsOnNewerPostAndPersistsRead() async {
        let suite = "ProgressUnreadTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let baseline = ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z")!
        let account = SessionReadAccount(serverURL: URL(string: "https://a.example")!, identity: "boss-1")
        let api = MutableHeadProgressAPI(head: Self.makePost(id: "old", createdAt: "2026-12-01T09:59:00Z"))
        let store = ProgressFeedStore(defaults: defaults)
        store.activateAccount(account, now: baseline)
        store.start(api: api)

        await store.checkForUnread(force: true, now: baseline)
        XCTAssertFalse(store.hasUnread, "Posts predating the baseline must not light the unread dot")

        api.head = Self.makePost(id: "new-1", createdAt: "2026-12-01T10:05:00Z")
        await store.checkForUnread(force: true, now: baseline.addingTimeInterval(300))
        XCTAssertTrue(store.hasUnread, "A post newer than the baseline must light the unread dot")

        store.setViewingFeed(true, now: baseline.addingTimeInterval(310))
        XCTAssertFalse(store.hasUnread, "Opening the Progress tab clears the dot immediately")

        let restored = ProgressFeedStore(defaults: defaults)
        restored.activateAccount(account, now: baseline.addingTimeInterval(320))
        restored.start(api: api)
        await restored.checkForUnread(force: true, now: baseline.addingTimeInterval(320))
        XCTAssertFalse(restored.hasUnread, "Read state persists across relaunch for the same account")
    }

    func testUnreadDetectsSameSecondPostAndIgnoresOlderHeadAfterDeletion() async {
        let suite = "ProgressUnreadSameSecond.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let t0 = ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z")!
        let t1 = ISO8601DateFormatter().date(from: "2026-12-01T10:05:00Z")!
        let account = SessionReadAccount(serverURL: URL(string: "https://a.example")!, identity: "boss-1")
        let api = MutableHeadProgressAPI(head: Self.makePost(id: "p1", createdAt: "2026-12-01T10:05:00Z"))
        let store = ProgressFeedStore(defaults: defaults)
        store.activateAccount(account, now: t0)
        store.start(api: api)

        await store.checkForUnread(force: true, now: t1)
        XCTAssertTrue(store.hasUnread)

        store.setViewingFeed(true, now: t1)
        store.setViewingFeed(false, now: t1)
        await store.checkForUnread(force: true, now: t1)
        XCTAssertFalse(store.hasUnread)

        api.head = Self.makePost(id: "p2", createdAt: "2026-12-01T10:05:00Z")
        await store.checkForUnread(force: true, now: t1)
        XCTAssertTrue(store.hasUnread, "A different post created in the same second must still trigger unread")

        api.head = Self.makePost(id: "p0", createdAt: "2026-12-01T10:04:00Z")
        await store.checkForUnread(force: true, now: t1)
        XCTAssertFalse(store.hasUnread, "Falling back to an older post after deletion must not trigger unread")
    }

    func testUnreadCheckThrottlesAutomaticChecksAndIsolatesAccounts() async {
        let suite = "ProgressUnreadThrottle.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let t0 = ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z")!
        let accountA = SessionReadAccount(serverURL: URL(string: "https://a.example")!, identity: "boss-a")
        let accountB = SessionReadAccount(serverURL: URL(string: "https://b.example")!, identity: "boss-b")
        let api = MutableHeadProgressAPI(head: Self.makePost(id: "p1", createdAt: "2026-12-01T10:01:00Z"))
        let store = ProgressFeedStore(defaults: defaults)
        store.activateAccount(accountA, now: t0)
        store.start(api: api)

        await store.checkForUnread(now: t0.addingTimeInterval(60))
        await store.checkForUnread(now: t0.addingTimeInterval(70))
        XCTAssertEqual(api.feedCalls, 1, "Unforced checks inside the throttle window must coalesce")

        await store.checkForUnread(force: true, now: t0.addingTimeInterval(70))
        XCTAssertEqual(api.feedCalls, 2)
        XCTAssertTrue(store.hasUnread)

        store.activateAccount(accountB, now: t0.addingTimeInterval(120))
        XCTAssertFalse(store.hasUnread, "Switching to an account with a later baseline clears the dot")
    }

    func testProgressTabIconRendersOriginalImagesForLightAndDark() {
        for scheme in [ColorScheme.light, .dark] {
            let image = ProgressTabIcon.unreadImage(for: scheme)
            XCTAssertEqual(image.renderingMode, .alwaysOriginal)
            XCTAssertGreaterThan(image.size.width, 0)
            XCTAssertGreaterThan(image.size.height, 0)
        }
    }

    private static func makePost(id: String, createdAt: String) -> ProgressPost {
        ProgressPost(id: id, project: "hiboss", agentId: "agent", agentName: "cli",
                     body: "Shipped", createdAt: createdAt)
    }
}

private final class MutableHeadProgressAPI: ProgressServing, @unchecked Sendable {
    var head: ProgressPost?
    var feedCalls = 0

    init(head: ProgressPost?) { self.head = head }

    func progressFeed(project _: String?, limit _: Int, before _: ProgressCursor?) async throws
        -> ProgressFeedPage
    {
        feedCalls += 1
        return ProgressFeedPage(posts: head.map { [$0] } ?? [])
    }

    func progressProjects() async throws -> [ProgressProject] { [] }
    func deleteProgressPost(id _: String) async throws {}
    func likeProgressPost(id _: String) async throws -> ProgressLikeState {
        ProgressLikeState(likeCount: 1, liked: true)
    }
    func unlikeProgressPost(id _: String) async throws -> ProgressLikeState {
        ProgressLikeState(likeCount: 0, liked: false)
    }
}

private final class DelayedProgressAPI: ProgressServing, @unchecked Sendable {
    var beforeCursors: [ProgressCursor?] = []

    func progressFeed(project _: String?, limit _: Int, before: ProgressCursor?) async throws
        -> ProgressFeedPage
    {
        beforeCursors.append(before)
        if before == nil {
            try await Task.sleep(for: .milliseconds(40))
            return ProgressFeedPage(
                posts: [post(id: "first", body: "first")],
                nextCursor: ProgressCursor(createdAt: "2026-08-14T09:00:00Z", id: "first")
            )
        }
        return ProgressFeedPage(posts: [post(id: "second", body: "second")])
    }

    func progressProjects() async throws -> [ProgressProject] { [] }

    func deleteProgressPost(id _: String) async throws {}

    func likeProgressPost(id _: String) async throws -> ProgressLikeState {
        ProgressLikeState(likeCount: 1, liked: true)
    }

    func unlikeProgressPost(id _: String) async throws -> ProgressLikeState {
        ProgressLikeState(likeCount: 0, liked: false)
    }

    private func post(id: String, body: String) -> ProgressPost {
        ProgressPost(
            id: id, project: "hiboss", agentId: "agent", agentName: "cli", body: body,
            createdAt: "2026-08-14T09:00:00Z")
    }
}

private final class FailingLikeAPI: ProgressServing, @unchecked Sendable {
    var likeCalls = 0

    func progressFeed(project _: String?, limit _: Int, before _: ProgressCursor?) async throws
        -> ProgressFeedPage
    {
        ProgressFeedPage(posts: [
            ProgressPost(
                id: "first", project: "hiboss", agentId: "agent", agentName: "cli",
                body: "first", createdAt: "2026-08-14T09:00:00Z"
            ),
        ])
    }

    func progressProjects() async throws -> [ProgressProject] { [] }
    func deleteProgressPost(id _: String) async throws {}
    func unlikeProgressPost(id _: String) async throws -> ProgressLikeState {
        ProgressLikeState(likeCount: 0, liked: false)
    }

    func likeProgressPost(id _: String) async throws -> ProgressLikeState {
        likeCalls += 1
        try await Task.sleep(for: .milliseconds(50))
        throw HibossAPIError.requestFailed(status: 500, message: "rejected")
    }
}
