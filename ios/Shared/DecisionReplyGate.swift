// The one admission point for every decision reply: Home, transcript, detail, notification
// actions and Live Activity intents. At most one submission per decision id is in flight.
// Exports: DecisionReplyGate, DecisionSubmission. Dependencies: Combine, HibossKit BossServing.

import Combine
import Foundation
import HibossKit

/// iOS copy for HibossKit's shared answerable rule.
extension DecisionAnswerability {
    var label: String? {
        switch self {
        case .checking: String(localized: "Checking…")
        case .closed: String(localized: "No longer open")
        case .open: nil
        }
    }
}

/// What became of one reply attempt.
enum DecisionSubmission: Equatable {
    case accepted
    case acceptedOn(AnsweringDevice)
    case alreadyResolved
    /// Nothing was recorded: the check or the send failed before the server could act on it.
    case failed(String)
    /// The send failed after the request may have reached the server, so it may have been recorded.
    case unconfirmed(String)
    /// Another reply for this decision was still in flight, so nothing was sent.
    case busy
}

@MainActor
final class DecisionReplyGate: ObservableObject {
    /// Shared by the app's surfaces and the intents that run in the app process.
    static let shared = DecisionReplyGate()

    /// The choice in flight per decision. Every reply button reads it to disable itself.
    @Published private(set) var inFlight: [MessageID: String] = [:]
    @Published private(set) var verifying: Set<MessageID> = []
    @Published private(set) var verificationTimedOut: Set<MessageID> = []
    private var generation = 0
    typealias AnswerabilityCheck = @MainActor (MessageID, DecisionAnswerability, Bool)
        -> DecisionAnswerability
    var currentAnswerability: AnswerabilityCheck?

    func locksControls(for id: MessageID) -> Bool {
        inFlight[id] != nil && (!verifying.contains(id) || verificationTimedOut.contains(id))
    }

    /// Called only at the inbox's account boundary; obsolete submissions retain no current slot.
    func reset() {
        generation += 1
        inFlight = [:]
        verifying = []
        verificationTimedOut = []
    }

    /// Sends the choice unless a reply for this decision is already in flight. The slot is
    /// released on every exit (success, already-resolved, failure, cancellation) and any
    /// Live Activity for the decision shows the submission, then its recorded outcome.
    /// `answers` is a form ask's structured answer; `choice` is then its readable summary.
    func submit(_ choice: String, answers: PanelValue? = nil, dismiss: DismissReason? = nil,
                to id: MessageID, via api: any BossServing,
                answerability: DecisionAnswerability? = nil, recheck: AnswerabilityCheck? = nil,
                onAuthorizationFailure: @MainActor (Error) -> Void) async -> DecisionSubmission {
        guard inFlight[id] == nil else { return .busy }
        let version = generation
        let text = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        inFlight[id] = text
        if answerability == nil { verifying.insert(id) }
        defer {
            if version == generation {
                inFlight[id] = nil
                verifying.remove(id)
                verificationTimedOut.remove(id)
            }
        }
        if dismiss == nil { await DecisionActivityLink.showSubmitting(text, for: id) }
        let progress = dismiss == nil ? submissionProgress(text, for: id, version: version) : nil
        defer { progress?.cancel() }
        let submission = await performSubmission(choice, answers: answers, dismiss: dismiss,
                                                 to: id, via: api,
                                                 answerability: answerability, recheck: recheck,
                                                 version: version,
                                                 onAuthorizationFailure: onAuthorizationFailure)
        progress?.cancel()
        guard version == generation, dismiss == nil else { return submission }
        await DecisionActivityLink.settle(id, after: submission, choice: text, api: api)
        return submission
    }

    private func performSubmission(_ choice: String, answers: PanelValue?, dismiss: DismissReason?,
                                   to id: MessageID, via api: any BossServing,
                                   answerability: DecisionAnswerability?, recheck: AnswerabilityCheck?,
                                   version: Int,
                                   onAuthorizationFailure: @MainActor (Error) -> Void) async
        -> DecisionSubmission {
        do {
            let verified: @MainActor () -> DecisionAnswerability
            if let answerability { verified = { answerability } }
            else { verified = try await loadAnswerability(for: id, via: api) }
            guard version == generation else { return .failed(String(localized: "Connection isn't ready.")) }
            guard !verificationTimedOut.contains(id) else {
                return .failed(String(localized: "This is taking longer than expected."))
            }
            verifying.remove(id)
            let check = recheck ?? currentAnswerability
            let state = check?(id, verified(), answerability == nil) ?? verified()
            if state != .open {
                return state == .closed ? .alreadyResolved : .failed(state.label ?? "")
            } else {
                do {
                    if let dismiss {
                        let flow = OptionFlowStore(historyRepliesVia: api)
                        if await flow.dismissHistory(id, reason: dismiss) { return .accepted }
                        switch flow.replyFeedback[id] {
                        case .alreadyResolved: return .alreadyResolved
                        case let .failed(message): return .failed(message)
                        case nil: return .failed(String(localized: "Connection isn't ready."))
                        }
                    }
                    switch try await reply(choice, answers: answers, to: id, via: api) {
                    case .accepted: return .accepted
                    case let .acceptedOn(device): return .acceptedOn(device)
                    case .alreadyResolved: return .alreadyResolved
                    }
                } catch where Self.mayHaveBeenRecorded(error) {
                    return .unconfirmed(error.localizedDescription)
                }
            }
        } catch {
            if version == generation, (error as? HibossAPIError)?.isAuthFailure == true {
                onAuthorizationFailure(error)
            }
            return .failed(error.localizedDescription)
        }
    }

    /// Whether a send that threw may still have been recorded. Only a refusal (4xx), a request the
    /// app never sent, or a connection that never opened proves it was not.
    nonisolated static func mayHaveBeenRecorded(_ error: Error) -> Bool {
        if case let .requestFailed(status, _)? = error as? HibossAPIError { return status >= 500 }
        if let error = error as? URLError { return !neverConnected.contains(error.code) }
        return !(error is CancellationError)
    }

    private nonisolated static let neverConnected: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
        .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
        .clientCertificateRequired, .badURL, .unsupportedURL, .dataNotAllowed, .internationalRoamingOff,
        .callIsActive, .appTransportSecurityRequiresSecureConnection,
    ]

    private func reply(_ choice: String, answers: PanelValue?, to id: MessageID,
                       via api: any BossServing) async throws -> ReplyOutcome {
        guard let answers else { return try await api.reply(to: id, with: choice) }
        guard let forms = api as? any AskFormAnswering else {
            throw HibossAPIError.requestFailed(status: 0, message: String(localized: "Connection isn't ready."))
        }
        return try await forms.reply(to: id, with: choice, answers: answers)
    }

    private func submissionProgress(_ text: String, for id: MessageID, version: Int) -> Task<Void, Never> {
        Task {
            do {
                try await Task.sleep(for: .milliseconds(300))
                guard version == generation else { return }
                await DecisionActivityLink.showSubmitting(text, for: id, progressVisible: true)
                try await Task.sleep(for: .milliseconds(7_700))
                guard version == generation else { return }
                if verifying.contains(id) { verificationTimedOut.insert(id) }
                await DecisionActivityLink.showSubmitting(text, for: id, progressVisible: true, slow: true)
            } catch { return }
        }
    }

    private func loadAnswerability(for id: MessageID, via api: any BossServing) async throws
        -> @MainActor () -> DecisionAnswerability {
        guard let service = api as? any RequiredInputServing else { return { .checking } }
        let inputs = try await service.fetchRequiredInputs()
        let today = TodaySnapshot(history: [], requiredInputs: inputs, health: .loading,
                                  coverageComplete: true, now: .now)
        let state = DecisionAnswerability(id: id, openIDs: Set(today.decisions.map(\.id)), loaded: true)
        if state == .closed {
            let message = try await api.fetchMessage(id).message
            if !message.isDecision { return { .open } }
        }
        return {
            let current = TodaySnapshot(history: [], requiredInputs: inputs, health: .loading,
                                        coverageComplete: true, now: .now)
            return DecisionAnswerability(id: id, openIDs: Set(current.decisions.map(\.id)), loaded: true)
        }
    }
}
