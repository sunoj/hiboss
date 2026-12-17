// How the Watch presents one decision's deadline and the state of its answer.
// Exports WatchDeadline and WatchAnswer. Compiled into both apps so the iPhone tests cover it;
// depends only on Foundation and WatchWire.

import Foundation

/// The deadline line under a decision. A default is never presented as an approval.
enum WatchDeadline: Equatable, Sendable {
    /// The agent takes `option` automatically at `at` if nobody answers.
    case defaultAt(Date, option: String)
    /// The ask closes unanswered at `at`.
    case expiresAt(Date)
    case none

    init(_ decision: WatchDecision) {
        guard let date = decision.deadline else {
            self = .none
            return
        }
        self = decision.defaultOption.map { .defaultAt(date, option: $0) } ?? .expiresAt(date)
    }

    func isPast(at now: Date) -> Bool {
        switch self {
        case let .defaultAt(date, _), let .expiresAt(date): date <= now
        case .none: false
        }
    }
}

/// One decision's answer on the Watch, from Send to the iPhone's outcome.
enum WatchAnswer: Equatable, Sendable {
    case sending(String, since: Date)
    case sent(String, at: Date)
    /// Closed before this answer could count, or by it when an earlier send's reply was lost.
    case closed(String, WatchClosure?)
    /// The iPhone got the request but its reply was lost: the answer may or may not be in.
    /// Checking again resends the same request, which the iPhone answers at most once.
    case unconfirmed(String)
    /// Nothing was sent; `reason` says why. The decision is still open.
    case failed(String, reason: Failure)

    enum Failure: Equatable, Sendable {
        case unreachable, busy, signedOut
        case other(String)
    }

    var choice: String {
        switch self {
        case let .sending(choice, _), let .sent(choice, _), let .closed(choice, _), let .unconfirmed(choice),
             let .failed(choice, _): choice
        }
    }

    var isSending: Bool {
        if case .sending = self { return true }
        return false
    }

    /// The state an iPhone outcome leaves the answer in.
    static func settled(_ choice: String, by outcome: WatchOutcome, at now: Date) -> WatchAnswer {
        switch outcome {
        case .sent: .sent(choice, at: now)
        case let .closed(closure): .closed(choice, closure)
        case .busy: .failed(choice, reason: .busy)
        case .signedOut: .failed(choice, reason: .signedOut)
        case let .failed(reason): .failed(choice, reason: .other(reason))
        case .unconfirmed: .unconfirmed(choice)
        }
    }
}
