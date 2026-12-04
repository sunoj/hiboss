// Shared wall filters, placement actions, and durable result acknowledgement.
// Exports PanelWallFilter and PanelLifecycleMenu for macOS and iOS.
// Dependencies: SwiftUI, PanelsModel, and task lifecycle contracts.

import SwiftUI

public struct PanelWallFilter: View {
    @ObservedObject var model: PanelsModel
    private let sections: [PanelWallSection]
    public init(model: PanelsModel, sections: [PanelWallSection] = PanelWallSection.allCases) {
        self.model = model
        self.sections = sections
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                picker.pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
                picker.pickerStyle(.menu)
            }
            Button(kitL("Acknowledge all")) { Task { await model.acknowledgeAll() } }
                .buttonStyle(.bordered)
                .disabled(model.section != .now || !model.nowTiles.contains(where: \.needsAcknowledgement))
                .opacity(model.section == .now ? 1 : 0)
                .accessibilityHidden(model.section != .now)
            #if os(iOS)
            NativeRefreshStatus(isRefreshing: model.isLoadingQuestions,
                                error: model.questionnaireError, title: kitL("Loading questions…"),
                                retry: { await model.refreshPendingQuestionnaires() })
            #else
            if let error = model.questionnaireError {
                Label(kitL("Questions unavailable"), systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                Text(verbatim: error).font(.caption).foregroundStyle(.secondary)
                Button(kitL("Retry questions")) { Task { await model.refreshPendingQuestionnaires() } }
                    .disabled(model.isLoadingQuestions && !model.didLoadQuestionnaires)
            }
            #endif
            if let error = model.preferenceError {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var picker: some View {
        Picker(kitL("Panels"), selection: $model.section) {
            ForEach(sections) { section in
                Text(verbatim: title(section) + " " + model.tiles(in: section).count.formatted()).tag(section)
            }
        }.accessibilityIdentifier("panel-wall-filter")
    }

    private func title(_ section: PanelWallSection) -> String {
        switch section {
        case .now: kitL("Now")
        case .needsInput: kitL("Needs input")
        case .ended: kitL("Ended")
        case .archived: kitL("Archived")
        }
    }
}

public struct PanelWallEmptyState: View {
    @ObservedObject var model: PanelsModel
    public init(model: PanelsModel) { self.model = model }
    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.section == .needsInput && model.isLoadingQuestions
                && !model.didLoadQuestionnaires {
                ProgressView(kitL("Loading questions…"))
            } else {
                Label(title, systemImage: model.section == .needsInput ? "text.bubble" : "rectangle.stack")
                    .font(.headline)
                Text(verbatim: message).font(.callout).foregroundStyle(.secondary)
                Button(kitL("Refresh")) { Task { await model.load() } }.disabled(model.isLoading)
                    .accessibilityIdentifier("panel-wall-refresh")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var title: String {
        if model.failureMessage != nil && !model.didLoadPanels { return kitL("Panels unavailable") }
        if model.section == .needsInput {
            return model.didLoadQuestionnaires || model.questionnaireError == nil
                ? kitL("No questions waiting") : kitL("Questions unavailable")
        }
        return kitL("No panels here")
    }
    private var message: String {
        if let failure = model.failureMessage, !model.didLoadPanels { return failure }
        if model.section == .needsInput {
            return model.didLoadQuestionnaires || model.questionnaireError == nil
                ? kitL("New questions from your agents appear here.")
                : kitL("Retry to check for unanswered questions.")
        }
        return kitL("Task progress and results appear here.")
    }
}
public struct PanelLifecycleMenu: View {
    let tile: PanelTile
    @ObservedObject var model: PanelsModel
    public init(tile: PanelTile, model: PanelsModel) { self.tile = tile; self.model = model }
    public var body: some View {
        if tile.metadata != nil {
            Button(tile.preference.placement == .pinned ? kitL("Unpin") : kitL("Pin"), systemImage: "pin") {
                Task { await model.setPreference(tile, placement: tile.preference.placement == .pinned
                    ? .automatic : .pinned) }
            }
            Button(tile.preference.placement == .archived
                ? kitL("Restore") : kitL("Archive"), systemImage: "archivebox") {
                Task { await model.setPreference(tile, placement: tile.preference.placement == .archived
                    ? .automatic : .archived) }
            }
            if tile.needsAcknowledgement {
                Button(kitL("Acknowledge"), systemImage: "checkmark.circle") {
                    Task { await model.setPreference(tile, acknowledge: true) }
                }
            }
        }
    }
}
public struct PanelOutcomeView: View {
    let tile: PanelTile
    public init(tile: PanelTile) { self.tile = tile }
    public var body: some View {
        if tile.followsFailedAttempt { PanelPreviousAttemptCaption() }
        if let result = tile.lifecycle.result {
            VStack(alignment: .leading, spacing: 6) {
                Label(result.title, systemImage: tile.statusSymbol).font(.headline)
                if let message = result.message {
                    Text(verbatim: message).font(.callout).foregroundStyle(.secondary)
                }
                if let date = tile.lifecycle.endingDate {
                    Text(date, style: .date).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A quiet note on a retry whose previous attempt failed; that attempt is in Ended.
public struct PanelPreviousAttemptCaption: View {
    public init() {}
    public var body: some View {
        Text(kitL("Previous attempt failed")).font(.caption).foregroundStyle(.secondary)
    }
}
