// Account-scoped local watermark tracking whether newer Progress posts have arrived.
// Exports: ProgressReadState persisted in UserDefaults per server and boss identity.
// Dependencies: Foundation, HibossKit (SessionReadAccount, ProgressPost).

import Foundation
import HibossKit

struct ProgressReadState {
    private struct Record: Codable, Equatable {
        var lastSeenAt: Date
        var seenIDsAtLastSeen: [String] = []
    }

    private let defaults: UserDefaults
    private var account: SessionReadAccount?
    private var record: Record?
    private static let maxSeenIDs = 50

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isActive: Bool { account != nil }

    mutating func activate(_ account: SessionReadAccount?, now: Date = .now) {
        guard account != self.account else { return }
        self.account = account
        guard let account else {
            record = nil
            return
        }
        let key = Self.storageKey(for: account)
        if let stored = defaults.data(forKey: key)
            .flatMap({ try? JSONDecoder().decode(Record.self, from: $0) }) {
            record = stored
        } else {
            record = Record(lastSeenAt: now, seenIDsAtLastSeen: [])
            persist()
        }
    }

    func isUnread(postDate: Date, postID: String) -> Bool {
        guard let record else { return false }
        if postDate > record.lastSeenAt { return true }
        if postDate == record.lastSeenAt {
            return !record.seenIDsAtLastSeen.contains(postID)
        }
        return false
    }

    mutating func markSeen(
        posts: [ProgressPost] = [],
        latest: (date: Date, id: String)? = nil,
        now: Date = .now
    ) {
        guard account != nil else { return }
        var candidates: [(date: Date, id: String)] = posts.compactMap { post in
            post.createdDate.map { ($0, post.id) }
        }
        if let latest { candidates.append(latest) }
        let newestPostDate = candidates.map(\.date).max()
        let previous = record
        let markDate = [now, previous?.lastSeenAt, newestPostDate].compactMap { $0 }.max() ?? now

        var idsAtMark = previous?.lastSeenAt == markDate
            ? Set(previous?.seenIDsAtLastSeen ?? [])
            : Set<String>()
        for item in candidates where item.date == markDate {
            idsAtMark.insert(item.id)
        }
        let updated = Record(
            lastSeenAt: markDate,
            seenIDsAtLastSeen: Array(idsAtMark.sorted().prefix(Self.maxSeenIDs))
        )
        guard updated != record else { return }
        record = updated
        persist()
    }

    private static func storageKey(for account: SessionReadAccount) -> String {
        let encoded = (try? JSONEncoder().encode([account.serverURL.absoluteString, account.identity])) ?? Data()
        return "hiboss.progressRead." + encoded.base64EncodedString()
    }

    private func persist() {
        guard let account, let record,
              let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: Self.storageKey(for: account))
    }
}

extension ProgressFeedStore {
    private static let unreadCheckThrottle: TimeInterval = 30

    func activateAccount(_ account: SessionReadAccount?, now: Date = .now) {
        readState.activate(account, now: now)
        recomputeUnread()
    }

    func setViewingFeed(_ viewing: Bool, now: Date = .now) {
        isViewingFeed = viewing
        guard viewing else { return }
        markSeen(now: now)
    }

    func checkForUnread(force: Bool = false, now: Date = .now) async {
        guard let api, !isViewingFeed else { return }
        if !force, let last = lastUnreadCheckAt, now.timeIntervalSince(last) < Self.unreadCheckThrottle {
            return
        }
        let generation = accountGeneration
        unreadCheckTask?.cancel()
        let task = Task { @MainActor [weak self] in
            guard let feed = try? await api.progressFeed(project: nil, limit: 1, before: nil),
                  !Task.isCancelled,
                  let self, generation == self.accountGeneration else { return }
            self.recordLatestHead(feed.posts.first, now: now)
        }
        unreadCheckTask = task
        await task.value
    }

    func recordLatestHead(_ head: ProgressPost?, now: Date = .now) {
        lastUnreadCheckAt = now
        guard let head, !isRemoved(head.id), let date = head.createdDate else {
            latestPost = nil
            hasUnread = false
            return
        }
        latestPost = (date, head.id)
        if isViewingFeed {
            markSeen(extraPosts: [head], now: now)
        } else {
            recomputeUnread()
        }
    }

    private func markSeen(extraPosts: [ProgressPost] = [], now: Date = .now) {
        guard readState.isActive else {
            hasUnread = false
            return
        }
        let unfiltered = loadedProject == nil ? posts : []
        readState.markSeen(posts: unfiltered + extraPosts, latest: latestPost, now: now)
        recomputeUnread()
    }

    private func recomputeUnread() {
        guard !isViewingFeed, let latestPost else {
            hasUnread = false
            return
        }
        hasUnread = readState.isUnread(postDate: latestPost.date, postID: latestPost.id)
    }
}
