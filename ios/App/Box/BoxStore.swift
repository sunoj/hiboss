// Activity Box state with superseding reads, opaque pagination and explicit deletion.
// Exports BoxStore; keeps earlier rows on failures and never retries writes automatically.
// Dependencies: Combine and HibossKit BoxServing.

import Combine
import Foundation
import HibossKit

@MainActor
final class BoxStore: ObservableObject {
    @Published var items: [BoxItem] = []
    @Published private(set) var didLoad = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var error: String?
    @Published private(set) var pageError: String?
    @Published private(set) var deleting: Set<String> = []
    @Published var deleteError: String?
    @Published private(set) var nextCursor: String?
    @Published private(set) var isSavingNote = false
    @Published private(set) var noteError: String?

    var collectionReadGeneration = 0
    @Published var collections: [BoxCollection] = []
    @Published var organizationError: String?
    @Published var organizing: Set<String> = []
    let collectionID: String?

    /// Creation-only URLs stay scoped to this Box connection and item.
    @Published var shareURLs: [String: [String: URL]] = [:]

    let api: (any BoxServing)?
    private var read: Task<Void, Never>?
    private var generation = 0
    private var deleted: Set<String> = []

    init(api: (any BoxServing)?, collectionID: String? = nil) {
        self.api = api
        self.collectionID = collectionID
    }

    static func connectionIdentity(_ config: ConnectionConfig?) -> [String] {
        guard let config else { return [] }
        return [config.serverURL.absoluteString, config.bossToken]
    }

    func refresh() async {
        read?.cancel()
        generation += 1
        let current = generation
        isRefreshing = true
        isLoadingMore = false
        let task = Task { await fetch(cursor: nil, generation: current) }
        read = task
        await task.value
        if current == generation { isRefreshing = false }
    }

    func loadMore() async {
        if isLoadingMore {
            await read?.value
            return
        }
        guard let cursor = nextCursor, !isRefreshing, !isLoadingMore else { return }
        isLoadingMore = true
        let current = generation
        let task = Task {
            await fetch(cursor: cursor, generation: current)
            if current == generation { isLoadingMore = false }
        }
        read = task
        await task.value
    }

    func loadSearchPages() async {
        while let cursor = nextCursor, !Task.isCancelled {
            await loadMore()
            if nextCursor == cursor || pageError != nil { break }
        }
    }

    func retryPage() async {
        read?.cancel()
        generation += 1
        isLoadingMore = false
        await loadMore()
    }

    private func fetch(cursor: String?, generation current: Int) async {
        guard let api else {
            error = String(localized: "Can't reach the server")
            didLoad = true
            return
        }
        do {
            let page = try await readPage(api, cursor: cursor, generation: current)
            guard current == generation, !Task.isCancelled else { return }
            let existing = cursor == nil ? Set<String>() : Set(items.map(\.id))
            let rows = page.items.filter { !deleted.contains($0.id) && !existing.contains($0.id) }
            items = cursor == nil ? rows : items + rows
            nextCursor = page.nextCursor
            error = nil
            pageError = nil
            didLoad = true
        } catch {
            guard current == generation, !Task.isCancelled else { return }
            let detail = Self.isReadCancellation(error)
                ? String(localized: "Check your connection, then tap Retry.") : error.localizedDescription
            if cursor == nil { self.error = detail }
            else { pageError = detail }
            didLoad = true
        }
    }

    /// URLSession can interrupt a read while the current task still owns its page.
    private func readPage(
        _ api: any BoxServing, cursor: String?, generation current: Int
    ) async throws -> BoxPage {
        let filters = BoxFilters(collection: collectionID)
        do {
            return try await api.boxItems(filters: filters, limit: 20, cursor: cursor)
        } catch where Self.isReadCancellation(error) {
            guard generation == current, !Task.isCancelled else { throw CancellationError() }
            return try await api.boxItems(filters: filters, limit: 20, cursor: cursor)
        }
    }

    static func isReadCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    func delete(_ item: BoxItem) async {
        guard let api, !deleting.contains(item.id) else { return }
        deleteError = nil
        deleting.insert(item.id)
        defer { deleting.remove(item.id) }
        do {
            try await api.deleteBoxItem(id: item.id, purge: false)
            deleted.insert(item.id)
            items.removeAll { $0.id == item.id }
            if !item.collectionIDs.isEmpty { await loadCollections() }
        } catch {
            deleteError = error.localizedDescription
        }
    }

    func saveNote(_ note: String, for item: BoxItem) async -> Bool {
        guard !isSavingNote, let editor = api as? any BoxNoteServing else { return false }
        isSavingNote = true
        noteError = nil
        defer { isSavingNote = false }
        do {
            let updated = try await editor.patchBoxItem(
                id: item.id, patch: BoxPatch(note: .value(note.isEmpty ? nil : note)))
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = updated }
            return true
        } catch {
            noteError = error.localizedDescription
            return false
        }
    }
}
