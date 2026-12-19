// Shared history fold and outcome coverage, including automatic-answer provenance.
// Exports: MessageThreadsTests for both native clients' thread contract.
// Dependencies: XCTest, Foundation and HibossKit.

import Foundation
@testable import HibossKit
import XCTest

final class MessageThreadsTests: XCTestCase {
    func testOpenDecisionAndElapsedDeadline() {
        let message = question(expiresAt: "2026-10-08T12:00:00Z")
        let thread = MessageThread(message: message)
        XCTAssertEqual(thread.outcome(at: Date(timeIntervalSince1970: 0)), .open)
        XCTAssertEqual(thread.outcome(at: Date(timeIntervalSince1970: 4_000_000_000)), .expired)
    }

    func testChosenOptionAndSource() {
        let thread = MessageThread(message: question(), replies: [reply("r", body: "Ship")])
        XCTAssertEqual(thread.outcome, .chosen(option: "Ship", source: "telegram"))
    }

    func testAutomaticReplyNeverBecomesABossChoice() {
        let answer = reply("r", body: "Hold", autoDefault: true)
        let thread = MessageThread(message: question(), replies: [answer])
        XCTAssertEqual(thread.outcome, .autoSelected(option: "Hold"))
        XCTAssertEqual(ThreadOutcome(reply: answer), .autoSelected(option: "Hold"))
    }

    func testDismissalIsNeitherAChoiceNorAFreeTextReply() {
        let answer = HistoryMessage(id: MessageID(rawValue: "d"), body: DismissReason.noneFit.replyBody,
                                    agentName: "worker", direction: "boss_to_agent", status: "sent",
                                    priority: "normal", replyTo: "q",
                                    metadata: MessageMetadata(options: [], source: "ios", dismissed: .noneFit),
                                    createdAt: "2026-10-08T10:01:00Z")
        let thread = MessageThread(message: question(), replies: [answer])
        XCTAssertEqual(thread.outcome, .dismissed(reason: .noneFit, source: "ios"))
    }

    func testParentOptionsExpiredOverridesUnmarkedReply() {
        let thread = MessageThread(message: question(optionsExpired: true),
                                   replies: [reply("r", body: "Hold")])
        XCTAssertEqual(thread.outcome, .autoSelected(option: "Hold"))
    }

    func testParentOptionsExpiredWithoutReplyUsesOnlyRecordedDefault() {
        let message = question(optionsExpired: true, defaultOption: " Hold ")
        XCTAssertEqual(MessageThread(message: message).outcome, .autoSelected(option: "Hold"))
        XCTAssertEqual(MessageThread(message: question(optionsExpired: true)).outcome,
                       .autoSelected(option: nil))
    }

    func testReplyMatchingNoOptionIsFreeTextAndDoesNotGuess() {
        let thread = MessageThread(message: question(), replies: [reply("r", body: " ship ")])
        XCTAssertEqual(thread.outcome, .replied(text: "ship", source: "telegram"))
    }

    func testExpiredWithoutReply() {
        XCTAssertEqual(MessageThread(message: question(status: "expired")).outcome, .expired)
    }

    func testResolvedParentWithoutLoadedReplyDoesNotInventAnAnswerOrExpiry() {
        XCTAssertEqual(MessageThread(message: question(status: "replied")).outcome, .none)
    }

    func testNoOptionsKeepsNestedRepliesWithoutADecisionOutcome() {
        let message = question(options: [])
        let answer = reply("r", body: "Thanks")
        let threads = MessageThread.fold([message, answer])
        XCTAssertEqual(threads, [MessageThread(message: message, replies: [answer])])
        XCTAssertEqual(threads.first?.outcome, ThreadOutcome.none)
    }

    func testMultipleRepliesKeepServerOrderAndNewestTimestampDecides() {
        let message = question()
        let early = reply("early", body: "Hold", at: "2026-10-08T10:01:00Z")
        let late = reply("late", body: "Ship", at: "2026-10-08T10:02:00Z")
        for replies in [[late, early], [early, late]] {
            let threads = MessageThread.fold([replies[0], message, replies[1]])
            XCTAssertEqual(threads, [MessageThread(message: message, replies: replies)])
            XCTAssertEqual(threads.first?.newestReply, late)
            XCTAssertEqual(threads.first?.outcome, .chosen(option: "Ship", source: "telegram"))
        }
    }

    func testNewestAutomaticReplyOverridesEarlierBossChoice() {
        let early = reply("early", body: "Ship", at: "2026-10-08T10:01:00Z")
        let late = reply("late", body: "Hold", autoDefault: true, at: "2026-10-08T10:02:00Z")
        let thread = MessageThread.fold([late, question(), early]).first
        XCTAssertEqual(thread?.replies, [late, early])
        XCTAssertEqual(thread?.outcome, .autoSelected(option: "Hold"))
    }

    func testNewestReplyAcceptsSQLiteAndMixedTimestampFormats() {
        let sql = reply("sql", body: "Hold", at: "2026-10-08 10:03:00")
        for date in ["2026-10-08 10:01:00", "2026-10-08T10:01:00Z"] {
            let earlier = reply("early", body: "Ship", at: date)
            let thread = MessageThread(message: question(), replies: [earlier, sql])
            XCTAssertEqual(thread.newestReply, sql)
            XCTAssertEqual(thread.outcome, .chosen(option: "Hold", source: "telegram"))
        }
    }

    func testUnlinkedBossMessagesStayStandaloneAndKeepRowOrder() {
        let orphan = reply("orphan", body: "Hold", parent: "missing")
        let standalone = reply("standalone", body: "Pause", parent: nil)
        let message = question()
        let threads = MessageThread.fold([orphan, message, standalone])
        XCTAssertEqual(threads.map(\.id), [orphan.id, message.id, standalone.id])
        XCTAssertTrue(threads[0].isBoss)
        XCTAssertEqual(threads[0].outcome, .none)
        XCTAssertEqual(threads[0].replies, [])
        XCTAssertEqual(orphan.agentName, message.agentName)
    }

    func testBothDirectionsLinkToLoadedParents() {
        let boss = reply("boss", body: "Pause", parent: nil)
        let bossChild = reply("boss-child", body: "Again", parent: "boss")
        let agent = HistoryMessage(id: "agent", body: "Update", direction: "agent_to_boss",
                                   status: "sent", priority: "normal", replyTo: "q", createdAt: "invalid")
        let threads = MessageThread.fold([question(), boss, bossChild, agent])
        XCTAssertEqual(threads.map(\.id), ["q", "boss"])
        XCTAssertEqual(threads[0].entries, [agent])
        XCTAssertEqual(threads[1].replies, [bossChild])
    }

    func testOptionAndReplyWhitespaceIsTrimmedBeforeExactMatching() {
        let thread = MessageThread(message: question(options: ["\n Ship \t", "Hold"]),
                                   replies: [reply("r", body: "\tShip\n")])
        XCTAssertEqual(thread.outcome, .chosen(option: "Ship", source: "telegram"))
    }

    func testDefaultEqualityAndSystemSourceDoNotImplyAutomaticChoice() {
        let answer = reply("r", body: "Hold", source: "system")
        let thread = MessageThread(message: question(defaultOption: "Hold"), replies: [answer])
        XCTAssertEqual(thread.outcome, .chosen(option: "Hold", source: "system"))
    }

    func testEqualOrInvalidTimestampsKeepFirstServerReply() {
        let first = reply("first", body: "Ship", at: "invalid")
        let second = reply("second", body: "Hold", at: "invalid")
        XCTAssertEqual(MessageThread(message: question(), replies: [first, second]).newestReply, first)
    }

    func testFollowUpChainAndInterleavedOrphanThread() {
        let root = question()
        let boss = reply("b", body: "Ship")
        let followUp = HistoryMessage(id: "f", body: "Done", direction: "agent_to_boss",
            status: "sent", priority: "normal", replyTo: "b", createdAt: "2026-10-08T10:03:00Z")
        let orphan = HistoryMessage(id: "o", body: "Update", direction: "agent_to_boss",
            status: "sent", priority: "normal", replyTo: "missing", createdAt: "2026-10-08T10:02:00Z")
        let orphanReply = reply("ob", body: "Thanks", parent: "o")
        let direct = HistoryMessage(id: "d", body: "Working", direction: "agent_to_boss",
            status: "sent", priority: "normal", replyTo: "q", createdAt: "2026-10-08T10:02:00Z")
        let threads = MessageThread.fold([followUp, orphan, orphanReply, direct, root, boss])
        XCTAssertEqual(threads.map(\.id), ["o", "q"])
        XCTAssertEqual(threads[0].entries, [orphanReply])
        XCTAssertEqual(threads[1].entries, [boss, direct, followUp])
        XCTAssertEqual(threads[1].replies, [boss])
        XCTAssertEqual(threads[1].outcome, .chosen(option: "Ship", source: "telegram"))
    }

    func testLongReplyChainVisitsEachLinkOnlyOnce() {
        let count = 512
        let replies = (1...count).map { i in
            reply(String(i), body: "Next", parent: i == 1 ? "q" : String(i - 1))
        }
        let history = Array(replies.reversed()) + [question()]
        let loaded = Dictionary(uniqueKeysWithValues: history.map { ($0.id.rawValue, $0) })
        var reads = 0
        let roots = MessageThread.rootIDs(history) { id in
            reads += 1
            return loaded[id]
        }
        XCTAssertEqual(roots, Array(repeating: "q", count: history.count))
        XCTAssertLessThanOrEqual(reads, history.count * 2)
        XCTAssertEqual(MessageThread.fold(history).first?.replies, Array(replies.reversed()))
    }

    func testCycleAndItsIncomingBranchesStayStandaloneInEitherOrder() {
        let history = [reply("left", body: "A", parent: "right"), reply("right", body: "B", parent: "left"),
                       reply("child", body: "C", parent: "left"), reply("next", body: "D", parent: "child")]
        for rows in [history, Array(history.reversed())] {
            let threads = MessageThread.fold(rows)
            XCTAssertEqual(threads.map(\.message), rows)
            XCTAssertTrue(threads.allSatisfy { $0.entries.isEmpty })
        }
    }

    func testDuplicateRowsKeepTheirOwnParentWhileChildrenUseTheFirstOccurrence() {
        let first = reply("duplicate", body: "first")
        let last = reply("duplicate", body: "second", parent: nil)
        let child = reply("child", body: "third", parent: "duplicate")
        let threads = MessageThread.fold([first, last, question(), child])
        XCTAssertEqual(threads.map(\.id), ["duplicate", "q"])
        XCTAssertEqual(threads.last?.replies, [first, child])
    }

    private func question(options: [String] = ["Ship", "Hold"], status: String = "delivered",
                          optionsExpired: Bool = false, defaultOption: String? = nil,
                          expiresAt: String? = nil) -> HistoryMessage {
        HistoryMessage(id: "q", body: "Ship?", agentName: "worker", direction: "agent_to_boss",
                       status: status, priority: "normal",
                       metadata: MessageMetadata(options: options, isExpired: optionsExpired,
                                                 defaultOption: defaultOption),
                       expiresAt: expiresAt, createdAt: "2026-10-08T10:00:00Z")
    }

    private func reply(_ id: String, body: String, parent: String? = "q", source: String = "telegram",
                       autoDefault: Bool = false, at: String = "2026-10-08T10:01:00Z") -> HistoryMessage {
        HistoryMessage(id: MessageID(rawValue: id), body: body, agentName: "worker",
                       direction: "boss_to_agent", status: "sent", priority: "normal", replyTo: parent,
                       metadata: MessageMetadata(options: [], source: source, isAutoDefault: autoDefault),
                       createdAt: at)
    }
}
