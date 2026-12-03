// Session facts and reply targets derived without changing shared decision ordering.
// Exports: SessionContext for the thread header, composer, and project inspector.
// Dependencies: HibossKit TodaySnapshot, ProjectSession, and HistoryTimestamp.

import Foundation
import HibossKit

struct SessionContext {
    let id: String
    let snapshot: OverviewSnapshot
    let inventory: [ProjectSession]
    let decisions: [AttentionItem]

    let pin: PinnedSession?

    init(id: String, snapshot: OverviewSnapshot, inventory: [ProjectSession], pin: PinnedSession? = nil) {
        self.pin = pin
        self.id = id
        self.snapshot = snapshot
        self.inventory = inventory
        self.decisions = snapshot.today.decisions.filter {
            SessionGrouping.sessionKey(for: $0.message) == id
        }
    }

    var facts: ProjectSession? { inventory.first { $0.id == id } }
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
    var newestAgentMessage: HistoryMessage? {
        replyTargets.max {
            (HistoryTimestamp.date(from: $0.createdAt) ?? .distantPast)
                < (HistoryTimestamp.date(from: $1.createdAt) ?? .distantPast)
        }
    }
    var replyTargets: [HistoryMessage] {
        guard snapshot.answerability.isLoaded else { return [] }
        // A form ask is answered through its form; text to it would be refused.
        return snapshot.messages(for: .session(id)).filter { message in
            snapshot.answerability.permitsReply(to: message) && message.metadata?.form == nil
        }
    }
    func replyTargetLabel(for message: HistoryMessage) -> String {
        if message.isDecision, snapshot.answerability.state(for: message.id) == .open {
            return L("Custom answer to: \(message.body)")
        }
        let firstLine = message.body.components(separatedBy: .newlines).first ?? message.body
        return L("Replying to: \(firstLine)")
    }
    var peers: [ProjectSession] {
        SessionPeers.recent(context: self, now: snapshot.now).map(\.session)
    }
}
