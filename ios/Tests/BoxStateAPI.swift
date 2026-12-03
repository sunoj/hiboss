// Scripts Box reads and deletes for the store tests.
// Records cursors so pagination and interruption recovery can be checked at the API boundary.

import Foundation
import HibossKit

actor BoxStateAPI: BoxServing {
    private var interruptions = 0
    private var failing = false
    private var deleteFails = true
    private(set) var cursors: [String?] = []
    private(set) var purges: [Bool] = []

    func interruptReads(_ count: Int) { interruptions = count }
    func failReads() { failing = true }
    func allowReads() { failing = false }
    func allowDelete() { deleteFails = false }

    func boxItems(filters _: BoxFilters, limit _: Int, cursor: String?) async throws -> BoxPage {
        cursors.append(cursor)
        if interruptions > 0 {
            interruptions -= 1
            throw URLError(.cancelled)
        }
        if failing { throw HibossAPIError.requestFailed(status: 503, message: "unavailable") }
        let first = BoxItem(id: "first", bossID: "boss", bossName: "Owner", kind: .text,
                            text: "First", createdAt: "2026-10-07T00:00:00Z")
        let second = BoxItem(id: "second", bossID: "boss", bossName: "Owner", kind: .text,
                             text: "Second", createdAt: "2026-10-06T00:00:00Z")
        return cursor == nil
            ? BoxPage(items: [first], nextCursor: "opaque-page") : BoxPage(items: [first, second])
    }

    func downloadBoxMedia(id _: String, to _: URL) async throws {}

    func deleteBoxItem(id _: String, purge: Bool) async throws {
        purges.append(purge)
        if deleteFails { throw HibossAPIError.requestFailed(status: 503, message: "unavailable") }
    }
}
