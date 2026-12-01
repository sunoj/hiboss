// Screen state for one channel's tracked events, shared by both apps: the list (active, suggested,
// off), whether this boss may confirm (admin or manager), the Suggest row's state, the hint's
// dismissed suggestions (kept per channel across launches) and every write. A stale activation
// (409 changed) reloads and hands back the newer version; `revision` bumps after each saved
// change so the screen reloads its charts. Exports ChannelTemplatesStore.
// Dependencies: Combine/Foundation, ChannelTemplateServing, ChannelTemplateError.

import Foundation

@MainActor
public final class ChannelTemplatesStore: ObservableObject {
    public enum Phase: Equatable, Sendable {
        case loading, loaded
        case failed(String)
    }

    /// The Suggest row: ready, asking, or greyed with its reason for the rest of the visit.
    public enum Suggest: Equatable, Sendable {
        case ready, working, unavailable, dailyLimit
    }

    public enum ProposeOutcome: Equatable, Sendable {
        case proposed(ChannelTemplate)
        case nothingRepeats
        case failed(String)
    }

    public enum SaveOutcome: Equatable, Sendable {
        case saved(ChannelTemplate)
        /// Someone changed it first; the newer version (nil when it is gone).
        case changed(ChannelTemplate?)
        case failed(String)
    }

    @Published public private(set) var templates: [ChannelTemplate] = []
    @Published public private(set) var phase: Phase = .loading
    @Published public private(set) var canConfirm = false
    @Published public private(set) var suggest: Suggest = .ready
    @Published public private(set) var dismissed: Set<String>
    @Published public private(set) var revision = 0

    public let sessionID: String
    private let api: (any ChannelTemplateServing)?
    private let defaults: UserDefaults
    private var dismissedKey: String { "tracked-events.dismissed.\(sessionID)" }

    public init(sessionID: String, api: (any ChannelTemplateServing)?, defaults: UserDefaults = .standard) {
        self.sessionID = sessionID
        self.api = api
        self.defaults = defaults
        dismissed = Set(defaults.stringArray(forKey: "tracked-events.dismissed.\(sessionID)") ?? [])
    }

    /// False until the first answer, so a hint never pushes the channel down after it drew.
    public var isSettled: Bool { phase != .loading }
    public var isAvailable: Bool { api != nil }

    /// Suggestions the hint shows: only to bosses who can confirm, minus those set aside.
    public var waiting: [ChannelTemplate] {
        guard canConfirm else { return [] }
        return templates.filter { $0.status == .proposed && !dismissed.contains($0.versionKey) }
    }

    public var activeCount: Int { templates.filter { $0.status == .active }.count }

    public func template(id: String) -> ChannelTemplate? { templates.first { $0.id == id } }

    public func load() async {
        guard let api else {
            phase = .loaded
            return
        }
        let role = (try? await api.canConfirmChannelTemplates()) ?? false
        do {
            let loaded = try await api.channelTemplates(sessionID: sessionID)
            canConfirm = role
            templates = ChannelTemplate.listOrder(loaded)
            phase = .loaded
            forgetDismissals(keeping: Set(loaded.map(\.versionKey)))
        } catch {
            canConfirm = role
            if phase == .loading { phase = .failed(Self.message(error)) }
        }
    }

    public func shapes() async throws -> [TemplateShape] {
        guard let api else { return [] }
        return try await api.channelTemplateShapes(sessionID: sessionID)
    }

    public func propose() async -> ProposeOutcome {
        guard let api, suggest == .ready else { return .failed(Self.message(ChannelTemplateError.unavailable)) }
        suggest = .working
        do {
            let template = try await api.proposeChannelTemplate(sessionID: sessionID)
            suggest = .ready
            replace(template)
            return .proposed(template)
        } catch let error as ChannelTemplateError {
            switch error {
            case .unavailable: suggest = .unavailable
            case .dailyLimit: suggest = .dailyLimit
            default: suggest = .ready
            }
            return error == .nothingRepeats ? .nothingRepeats : .failed(Self.message(error))
        } catch {
            suggest = .ready
            return .failed(Self.message(error))
        }
    }

    /// Confirms a suggestion, turns an off template back on, or saves an edit and activates it.
    public func activate(_ template: ChannelTemplate, spec: TemplateSpec? = nil) async -> SaveOutcome {
        await save(template.id, change: .activate(template, spec: spec))
    }

    public func turnOff(_ template: ChannelTemplate) async -> SaveOutcome {
        await save(template.id, change: .disable)
    }

    /// "Write one by hand": stores the spec as a suggestion, then confirms it. When confirming
    /// fails the suggestion stays listed; `createSuggestion` plus `activate` lets a form keep it.
    public func create(_ spec: TemplateSpec) async -> SaveOutcome {
        let created = await createSuggestion(spec)
        guard case let .saved(template) = created else { return created }
        return await activate(template)
    }

    /// Stores `spec` as a suggestion (status "proposed", source "boss").
    public func createSuggestion(_ spec: TemplateSpec) async -> SaveOutcome {
        guard let api else { return .failed(Self.message(ChannelTemplateError.unavailable)) }
        do {
            let created = try await api.createChannelTemplate(spec, sessionID: sessionID)
            replace(created)
            return .saved(created)
        } catch {
            return .failed(Self.message(error))
        }
    }

    /// Deletes an off template and its records; nil on success, else the reason.
    public func delete(_ template: ChannelTemplate) async -> String? {
        guard let api else { return Self.message(ChannelTemplateError.unavailable) }
        do {
            try await api.deleteChannelTemplate(template.id, sessionID: sessionID)
            templates.removeAll { $0.id == template.id }
            revision += 1
            return nil
        } catch {
            return Self.message(error)
        }
    }

    /// "Not now": the suggestion stays listed; the hint hides until a new suggestion arrives.
    public func dismissHint(_ template: ChannelTemplate) {
        dismissed.insert(template.versionKey)
        defaults.set(dismissed.sorted(), forKey: dismissedKey)
    }

    private func save(_ id: String, change: ChannelTemplateChange) async -> SaveOutcome {
        guard let api else { return .failed(Self.message(ChannelTemplateError.unavailable)) }
        do {
            let saved = try await api.updateChannelTemplate(id, change: change, sessionID: sessionID)
            replace(saved)
            revision += 1
            return .saved(saved)
        } catch ChannelTemplateError.changed {
            await load()
            return .changed(template(id: id))
        } catch {
            return .failed(Self.message(error))
        }
    }

    private func replace(_ template: ChannelTemplate) {
        var next = templates.filter { $0.id != template.id }
        if let index = templates.firstIndex(where: { $0.id == template.id }) {
            next.insert(template, at: index)
        } else {
            next.append(template)
        }
        templates = ChannelTemplate.listOrder(next)
    }

    private func forgetDismissals(keeping current: Set<String>) {
        let kept = dismissed.intersection(current)
        guard kept != dismissed else { return }
        dismissed = kept
        defaults.set(kept.sorted(), forKey: dismissedKey)
    }

    static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
