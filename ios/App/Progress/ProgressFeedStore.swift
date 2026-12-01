// Progress feed view model: pull-to-refresh, project filter, cursor pagination.
// Exports: ProgressFeedStore driving the Progress tab.
// Dependencies: Combine, HibossKit ProgressServing.

import Combine
import Foundation
import HibossKit

@MainActor
final class ProgressFeedStore: ObservableObject {
    @Published private(set) var posts: [ProgressPost] = []
    @Published private(set) var projects: [ProgressProject] = []
    @Published private(set) var selectedProject: String?
    @Published private(set) var loadError: String?
    @Published private(set) var paginationError: String?
    @Published private(set) var loadedAt: Date?
    @Published private(set) var didLoad = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var likingIDs: Set<String> = []
    @Published private(set) var likeErrors: [String: String] = [:]

    @Published private(set) var canDelete = false
    @Published private(set) var deletingIDs: Set<String> = []
    @Published var hasUnread = false
    private var removedIDs: Set<String> = []
    private var roleTask: Task<Void, Never>?
    var unreadCheckTask: Task<Void, Never>?
    var accountGeneration = 0
    var readState: ProgressReadState
    var latestPost: (date: Date, id: String)?
    var isViewingFeed = false
    var lastUnreadCheckAt: Date?

    private var authorizationObservation: AnyCancellable?

    init(defaults: UserDefaults = .standard) {
        self.readState = ProgressReadState(defaults: defaults)
        authorizationObservation = AccountAuthorization.shared.observe { [weak self] _ in
            self?.stop()
        }
    }

    var api: (any ProgressServing)?
    private var nextCursor: ProgressCursor?
    var loadedProject: String?
    private var operation: Task<Void, Never>?
    private var refreshGeneration = 0
    private static let pageSize = 20

    var canLoadMore: Bool {
        nextCursor != nil && loadedProject == selectedProject && loadError == nil && paginationError == nil
    }

    func start(api: any ProgressServing) {
        self.api = api
        roleTask?.cancel()
        canDelete = false
        guard let source = api as? any ProgressRoleServing else { return }
        roleTask = Task { [weak self] in
            let role = try? await source.fetchBossIdentity().role
            guard !Task.isCancelled else { return }
            self?.canDelete = role == "admin" || role == "manager"
        }
    }

    func stop() {
        api = nil
        roleTask?.cancel()
        unreadCheckTask?.cancel()
        unreadCheckTask = nil
        canDelete = false
        hasUnread = false
        latestPost = nil
        lastUnreadCheckAt = nil
        accountGeneration += 1
        removedIDs = []
        deletingIDs = []
        posts = []
        projects = []
        selectedProject = nil
        operation?.cancel()
        operation = nil
        nextCursor = nil
        loadedProject = nil
        loadedAt = nil
        didLoad = false
        loadError = nil
        paginationError = nil
        isLoadingMore = false
        isRefreshing = false
        likingIDs = []
        likeErrors = [:]
        refreshGeneration += 1
    }

    func isRemoved(_ id: String) -> Bool { removedIDs.contains(id) }

    static func groupProjects(_ rows: [ProgressProject]) -> [ProgressProject] {
        Dictionary(grouping: rows, by: \.slug).map { slug, projects in
            ProgressProject(project: slug, count: projects.reduce(0) { $0 + $1.count },
                lastPostAt: projects.compactMap(\.lastPostAt).max(), agentId: "",
                projectRef: projects.compactMap(\.projectRef).first)
        }.sorted { $0.slug < $1.slug }
    }

    func selectProject(_ project: String?) {
        selectedProject = project
        Task { await refresh() }
    }

    func refresh() async {
        guard api != nil else { return }
        let previous = operation
        let current = Task { @MainActor [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.performRefresh()
        }
        operation = current
        await current.value
    }

    func retryRefresh() async {
        operation?.cancel()
        operation = nil
        await refresh()
    }

    private func performRefresh() async {
        guard let api else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        isRefreshing = true
        defer { if generation == refreshGeneration { isRefreshing = false } }
        let project = selectedProject
        do {
            let feed = try await api.progressFeed(
                project: project, limit: Self.pageSize, before: nil
            )
            guard !Task.isCancelled else { return }
            posts = feed.posts.filter { !removedIDs.contains($0.id) }
            nextCursor = feed.nextCursor
            loadedProject = project
            loadedAt = .now
            loadError = nil
            paginationError = nil
            didLoad = true
            if project == nil { recordLatestHead(posts.first) }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
            return
        }
        if let list = try? await api.progressProjects() {
            guard !Task.isCancelled else { return }
            projects = Self.groupProjects(list)
        }
    }

    func loadMore() async {
        guard api != nil else { return }
        let previous = operation
        let current = Task { @MainActor [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.performLoadMore()
        }
        operation = current
        await current.value
    }

    private func performLoadMore() async {
        guard let api, let cursor = nextCursor, canLoadMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let feed = try await api.progressFeed(
                project: selectedProject, limit: Self.pageSize, before: cursor
            )
            guard !Task.isCancelled else { return }
            let existing = Set(posts.map(\.id))
            posts.append(contentsOf: feed.posts.filter { !existing.contains($0.id) && !removedIDs.contains($0.id) })
            nextCursor = feed.nextCursor
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            paginationError = error.localizedDescription
        }
    }

    func remove(_ id: String) async -> String? {
        guard canDelete, let api, deletingIDs.insert(id).inserted else { return nil }
        let generation = accountGeneration
        defer { if generation == accountGeneration { deletingIDs.remove(id) } }
        do {
            try await api.deleteProgressPost(id: id)
            guard generation == accountGeneration else { return nil }
            removedIDs.insert(id)
            posts.removeAll { $0.id == id }
            await refresh()
            return nil
        } catch {
            return generation == accountGeneration ? error.localizedDescription : nil
        }
    }

    func toggleLike(id: String) async {
        guard api != nil, !likingIDs.contains(id) else { return }
        likingIDs.insert(id)
        likeErrors[id] = nil
        defer { likingIDs.remove(id) }
        let previous = operation
        let current = Task { @MainActor [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.performToggleLike(id: id)
        }
        operation = current
        await current.value
    }

    private func performToggleLike(id: String) async {
        guard let api, let index = posts.firstIndex(where: { $0.id == id }) else { return }
        let original = posts[index]
        let nextLiked = !original.liked
        let nextCount = max(0, original.likeCount + (nextLiked ? 1 : -1))
        posts[index] = original.withLike(count: nextCount, liked: nextLiked)
        do {
            let result = nextLiked
                ? try await api.likeProgressPost(id: id)
                : try await api.unlikeProgressPost(id: id)
            guard !Task.isCancelled else { return }
            if let index = posts.firstIndex(where: { $0.id == id }) {
                posts[index] = posts[index].withLike(count: result.likeCount, liked: result.liked)
            }
        } catch is CancellationError {
            return
        } catch {
            likeErrors[id] = String(localized: "Couldn't update this like. Try again.")
            if let index = posts.firstIndex(where: { $0.id == id }) {
                posts[index] = original
            }
        }
    }
}
