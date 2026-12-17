// The account's single session inventory, kept current by incremental deltas from the server.
// Exports SessionInventory: id, project and heartbeat indexes updated per changed row, never rebuilt.
// Dependencies: Foundation, Observation, ProjectSession and SessionInventoryPage.

import Foundation
import Observation

@MainActor
@Observable
public final class SessionInventory {
    /// Bumped by every applied change; readers register on it through the accessors below.
    public private(set) var revision = 0
    @ObservationIgnored private var byID: [String: ProjectSession] = [:]
    @ObservationIgnored private var heartbeats: [String: Date] = [:]
    @ObservationIgnored private var byProjectID: [String: Set<String>] = [:]
    @ObservationIgnored private var bySlug: [String: Set<String>] = [:]
    @ObservationIgnored private var byName: [String: Set<String>] = [:]
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var inFlight: Task<Void, Error>?
    @ObservationIgnored private var ordered: (revision: Int, sessions: [ProjectSession])?

    public init(sessions: [ProjectSession] = []) {
        if !sessions.isEmpty { apply(SessionInventoryPage(sessions: sessions), replacing: true) }
    }

    public var count: Int { access(); return byID.count }
    public func session(id: String) -> ProjectSession? { access(); return byID[id] }
    public func lastSeen(id: String) -> Date? { access(); return heartbeats[id] }

    /// Newest heartbeat first, built once per revision for callers that list every session.
    public var sessions: [ProjectSession] {
        access()
        if let ordered, ordered.revision == revision { return ordered.sessions }
        let sorted = Self.ordered(byID.values)
        ordered = (revision, sorted)
        return sorted
    }

    /// Sessions of one project: the same id, or the same slug for sessions without a project id.
    public func members(projectID: String?, slug: String?) -> [ProjectSession] {
        access()
        var ids = projectID.flatMap { byProjectID[$0] } ?? []
        let slugged = slug.flatMap { bySlug[$0] } ?? []
        ids.formUnion(projectID == nil ? slugged : slugged.filter { byID[$0].map(Self.projectID) == .some(nil) })
        return ids.compactMap { byID[$0] }
    }

    /// Sessions whose project id, slug, display name or label equals one of `names`, ignoring case;
    /// newest heartbeat first. Callers apply their exact rule to this short list.
    public func sessions(named names: [String]) -> [ProjectSession] {
        access()
        let ids = names.reduce(into: Set<String>()) { ids, name in ids.formUnion(byName[name.lowercased()] ?? []) }
        return Self.ordered(ids.compactMap { byID[$0] })
    }

    /// Reads the changes since the last read (everything the first time) and applies them.
    /// Concurrent callers share one request; a refused cursor alone falls back to a full read.
    public func refresh(using api: any SessionsServing) async throws {
        if let inFlight { return try await inFlight.value }
        let task = Task { try await self.load(api) }
        inFlight = task
        defer { inFlight = nil }
        try await task.value
    }

    /// Forgets every row and the cursor, for a sign-out or an account switch.
    public func reset() {
        generation += 1
        inFlight?.cancel()
        inFlight = nil
        cursor = nil
        guard !byID.isEmpty else { return }
        apply(SessionInventoryPage(sessions: []), replacing: true)
    }

    private func load(_ api: any SessionsServing) async throws {
        let started = generation
        let page: SessionInventoryPage, replacing: Bool
        if let cursor {
            do {
                (page, replacing) = (try await api.sessionPage(after: cursor), false)
            } catch HibossAPIError.requestFailed(let status, _) where status == 400 || status == 409 {
                (page, replacing) = (try await api.sessionPage(after: nil), true)
            }
        } else {
            (page, replacing) = (try await api.sessionPage(after: nil), true)
        }
        guard started == generation else { return }
        cursor = page.cursor
        apply(page, replacing: replacing)
    }

    func apply(_ page: SessionInventoryPage, replacing: Bool) {
        var changed = replacing && !byID.isEmpty
        if replacing { byID = [:]; heartbeats = [:]; byProjectID = [:]; bySlug = [:]; byName = [:] }
        for id in page.removed ?? [] { changed = remove(id) || changed }
        for session in page.sessions { changed = upsert(session) || changed }
        if changed { revision += 1 }
    }

    private func upsert(_ session: ProjectSession) -> Bool {
        if let old = byID[session.id] {
            guard old != session else { return false }
            unindex(old)
        }
        byID[session.id] = session
        heartbeats[session.id] = session.lastSeenDate
        if let projectID = Self.projectID(session) { byProjectID[projectID, default: []].insert(session.id) }
        if let slug = Self.slug(session) { bySlug[slug, default: []].insert(session.id) }
        for name in Self.names(session) { byName[name, default: []].insert(session.id) }
        return true
    }

    private func remove(_ id: String) -> Bool {
        guard let old = byID.removeValue(forKey: id) else { return false }
        heartbeats[id] = nil
        unindex(old)
        return true
    }

    private func unindex(_ session: ProjectSession) {
        if let projectID = Self.projectID(session) { byProjectID[projectID]?.remove(session.id) }
        if let slug = Self.slug(session) { bySlug[slug]?.remove(session.id) }
        for name in Self.names(session) { byName[name]?.remove(session.id) }
    }

    private func access() { _ = revision }

    nonisolated static func projectID(_ session: ProjectSession) -> String? {
        session.projectId ?? session.projectRef?.id
    }

    nonisolated static func names(_ session: ProjectSession) -> Set<String> {
        let ref = session.projectRef
        let values = [ref?.id, ref?.slug, ref?.displayName, session.projectId, session.projectSlug,
                      session.displayLabel, session.id]
        return Set(values.compactMap { $0?.lowercased() })
    }

    nonisolated static func slug(_ session: ProjectSession) -> String? {
        session.projectRef?.slug ?? session.projectSlug
    }

    /// The server's full-list order: newest `last_seen_at` first ("yyyy-MM-dd HH:mm:ss" sorts as text).
    nonisolated static func ordered(_ sessions: some Sequence<ProjectSession>) -> [ProjectSession] {
        sessions.sorted { lhs, rhs in
            let left = lhs.lastSeenAt ?? "", right = rhs.lastSeenAt ?? ""
            return left == right ? lhs.id < rhs.id : left > right
        }
    }
}
