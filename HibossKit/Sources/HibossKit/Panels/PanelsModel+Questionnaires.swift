// Discovers unanswered questionnaires independently of wall placement and visibility.
// Exports pending counts and refresh behavior for both native panel clients.
// Dependencies: QuestionnaireServing, panel lifecycle, and anchored server clocks.

import Foundation

extension PanelsModel {
    public var pendingQuestionnaireCount: Int { tiles.reduce(0) { $0 + pendingCount(for: $1) } }

    public func pendingCount(for tile: PanelTile) -> Int {
        guard !tile.lifecycle.taskState.isEnded else { return 0 }
        return pendingCount(for: tile, blockingOnly: false)
    }

    func pendingCount(for tile: PanelTile, blockingOnly: Bool) -> Int {
        let reference = serverNow(for: tile.id)
        return pendingQuestionnaires.filter {
            (!blockingOnly || $0.blocking) && $0.panelId == tile.id && (panelDate($0.expiresAt).map { $0 > reference } ?? true)
        }.count
    }

    public func refreshPendingQuestionnaires() async {
        invalidateQuestionnaireCoverage(preservingCached: true)
        if isFetching { needsReconcile = true }
        let generation = questionnaireGeneration
        do {
            let service = try await panelService()
            guard generation == questionnaireGeneration else { return }
            if let relayConfig { startWallSubscription(config: relayConfig) }
            await refreshPendingQuestionnaires(using: service as? any QuestionnaireServing)
        } catch {
            guard generation == questionnaireGeneration else { return }
            questionnaireError = error.localizedDescription
        }
    }

    func refreshPendingQuestionnaires(
        using service: (any QuestionnaireServing)?, generation: UInt64? = nil
    ) async {
        guard !isDemoMode else { return }
        if generation == nil { invalidateQuestionnaireCoverage(preservingCached: true) }
        guard !isLoadingQuestions else {
            if generation != activeQuestionnaireGeneration { needsReconcile = true }
            return
        }
        guard let service else { return }
        let generation = generation ?? questionnaireGeneration
        activeQuestionnaireGeneration = generation
        isLoadingQuestions = true
        let wallWasConnected = isWallConnected
        questionnaireOperation += 1
        let operation = questionnaireOperation
        defer {
            if operation == questionnaireOperation { finishQuestionnaireFetch() }
        }
        do {
            var fetched = try await service.fetchPendingQuestionnaires()
            if wallConnection != nil, !wallWasConnected, isWallConnected,
               generation == questionnaireGeneration {
                fetched = try await service.fetchPendingQuestionnaires()
            }
            try Task.checkCancellation()
            guard generation == questionnaireGeneration else { return }
            installQuestionnaires(fetched)
        } catch is CancellationError {
            return
        } catch {
            guard generation == questionnaireGeneration else { return }
            if AccountAuthorization.shared.reject(error) { return }
            questionnaireError = error.localizedDescription
        }
    }

    private func installQuestionnaires(_ fetched: [PendingQuestionnaire]) {
        pendingQuestionnaires = fetched
        didLoadQuestionnaires = true
        questionnaireError = nil
        hasCompleteQuestionnaires = (wallConnection == nil || isWallConnected)
            && !needsReconcile && reconciliationTask == nil
        if hasCompleteQuestionnaires {
            StartupLog.record("questionnaires complete", count: fetched.count)
        }
    }

    private func finishQuestionnaireFetch() {
        isLoadingQuestions = false
        if !isFetching { retainedRefreshCoverage = false }
        // The re-read ended: from here only a complete check counts, even while panels still load.
        retainedQuestionnaireCoverage = false
        activeQuestionnaireGeneration = nil
        if needsReconcile, !isFetching { needsReconcile = false; reconcileSoon() }
    }

    func invalidateQuestionnaireCoverage(preservingCached: Bool = false) {
        questionnaireGeneration &+= 1
        #if os(macOS)
        retainedRefreshCoverage = preservingCached && (hasCompleteCoverage || retainedRefreshCoverage)
        #endif
        retainedQuestionnaireCoverage = preservingCached
            && (hasCompleteQuestionnaires || retainedQuestionnaireCoverage)
        hasCompleteQuestionnaires = false
    }
}
