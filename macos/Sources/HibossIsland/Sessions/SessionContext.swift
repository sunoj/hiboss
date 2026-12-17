// Session facts and reply targets derived without changing shared decision ordering.
// Exports: SessionContext for the thread header, composer, and project inspector.
// Dependencies: HibossKit TodaySnapshot, ProjectSession, and HistoryTimestamp.

import Foundation
import HibossKit

struct SessionContext {
    let id: String
    let snapshot: OverviewSnapshot
    /// The live account inventory, shared by reference: a cached context never pins a stale copy.
    let inventory: SessionInventory
    let decisions: [AttentionItem]
    let replyTargets: [HistoryMessage]
    let newestAgentMessage: HistoryMessage?
    private let replyIndices: [MessageID: Int]

    let pin: PinnedSession?
    /// Read in the creating view's body, which therefore redraws when the inventory changes.
    let facts: ProjectSession?

    @MainActor
    init(id: String, snapshot: OverviewSnapshot, inventory: SessionInventory, pin: PinnedSession? = nil) {
        self.pin = pin
        facts = inventory.session(id: id)
        self.id = id
        self.snapshot = snapshot
        self.inventory = inventory
        self.decisions = snapshot.today.decisions.filter {
            SessionGrouping.sessionKey(for: $0.message) == id
        }
        // The editor reads the target several times per layout and keystroke.
        // A form ask is answered through its form and cannot accept a text reply.
        replyTargets = snapshot.answerability.isLoaded ? snapshot.messages(for: .session(id)).filter {
            snapshot.answerability.permitsReply(to: $0) && $0.metadata?.form == nil
        } : []
        replyIndices = Dictionary(replyTargets.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        newestAgentMessage = replyTargets.max {
            (HistoryTimestamp.date(from: $0.createdAt) ?? .distantPast)
                < (HistoryTimestamp.date(from: $1.createdAt) ?? .distantPast)
        }
    }

    var summary: TodaySession? {
        let directory = snapshot.today.sessionDirectory
        return (directory.needsYou + directory.working + directory.idle).first { $0.id == id }
    }
    var project: String? { facts?.projectRef?.slug ?? facts?.projectSlug }
    var title: String { facts?.namedLabel ?? summary?.projectLabel ?? pin?.label ?? L("Session") }
    var avatarProject: ProjectIdentity {
        facts?.avatarProject ?? ProjectIdentity(id: id, slug: title, displayName: title)
    }
    var branch: String? { facts?.branch ?? summary?.branch ?? pin?.branch }

    func replyTarget(id: MessageID) -> HistoryMessage? {
        replyIndices[id].map { replyTargets[$0] }
    }

    func replyTargetLabel(for message: HistoryMessage) -> String {
        if message.isDecision, snapshot.answerability.state(for: message.id) == .open {
            return L("Custom answer to: \(message.body)")
        }
        let firstLine = message.body.components(separatedBy: .newlines).first ?? message.body
        return L("Replying to: \(firstLine)")
    }
    @MainActor var peers: [ProjectSession] {
        SessionPeers.recent(context: self, now: snapshot.now).map(\.session)
    }
}
