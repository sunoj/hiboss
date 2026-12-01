// Demo tracked events (channel templates) for the bot-channel variants, kept in memory per launch:
// deploy-bot has Deploys and Failed deploys active, Rollbacks suggested and Health checks off;
// billing-bot has Invoices active and Refunds suggested; `counts` has Deploys off. Switches:
// HIBOSS_DEMO_BOT_ROLE=viewer (read-only, no hint), HIBOSS_DEMO_BOT_PROPOSE=unavailable|daily_limit|
// nothing_repeats (Suggest answers that), HIBOSS_DEMO_BOT_CHANGED=1 (the first confirm meets a newer
// version: 409 changed). Made-up bots only. Exports DemoTemplates and DemoBossAPI's
// ChannelTemplateServing. Dependencies: Foundation, HibossKit, DemoBotChannel, DemoTrackedEventSpecs.

import Foundation
import HibossKit

final class DemoTemplates: @unchecked Sendable {
    static let shared = DemoTemplates()
    private let lock = NSLock()
    private var stored: [ChannelTemplate]?
    private var stamp = 0
    private var changedOnce = false

    private static var environment: [String: String] { ProcessInfo.processInfo.environment }
    static var isViewer: Bool { environment["HIBOSS_DEMO_BOT_ROLE"] == "viewer" }

    var all: [ChannelTemplate] {
        lock.withLock {
            if stored == nil { stored = DemoTrackedEventSpecs.templates(variant: DemoBotChannel.variant) }
            return stored ?? []
        }
    }

    func isActive(_ id: String) -> Bool { all.contains { $0.id == id && $0.status == .active } }

    func add(_ template: ChannelTemplate) {
        _ = all
        lock.withLock { stored?.append(template) }
    }

    func remove(_ id: String) {
        _ = all
        lock.withLock { stored?.removeAll { $0.id == id } }
    }

    /// Applies a PUT the way the server does: activating needs the current `updated_at`.
    func update(_ id: String, change: ChannelTemplateChange) throws -> ChannelTemplate {
        _ = all
        return try lock.withLock {
            guard let index = stored?.firstIndex(where: { $0.id == id }), let current = stored?[index] else {
                throw ChannelTemplateError.notFound
            }
            if change.status == .active, Self.environment["HIBOSS_DEMO_BOT_CHANGED"] == "1", !changedOnce {
                changedOnce = true
                stored?[index] = next(current, name: "Service rollbacks", status: current.status, spec: nil)
                throw ChannelTemplateError.changed
            }
            if change.status == .active, change.ifUpdatedAt != current.updatedAt { throw ChannelTemplateError.changed }
            let active = stored?.filter { $0.status == .active && $0.id != id }.count ?? 0
            if change.status == .active, active >= ChannelTemplateLimits.activePerChannel {
                throw ChannelTemplateError.tooManyTemplates
            }
            let updated = next(current, name: nil, status: change.status ?? current.status, spec: change.spec)
            stored?[index] = updated
            return updated
        }
    }

    private func next(_ template: ChannelTemplate, name: String?, status: ChannelTemplate.Status,
                      spec: TemplateSpec?) -> ChannelTemplate {
        stamp += 1
        var spec = spec ?? template.spec
        if let name { spec.name = name }
        return ChannelTemplate(id: template.id, name: spec.name, status: status, source: template.source, spec: spec,
                               createdAt: template.createdAt,
                               updatedAt: Date().addingTimeInterval(Double(stamp)).ISO8601Format(), seen: template.seen)
    }
}

extension DemoBossAPI: ChannelTemplateServing {
    func channelTemplates(sessionID: String) async throws -> [ChannelTemplate] { DemoTemplates.shared.all }

    func createChannelTemplate(_ spec: TemplateSpec, sessionID: String) async throws -> ChannelTemplate {
        try await write()
        let template = DemoTrackedEventSpecs.template("tpl-\(UUID().uuidString.prefix(8).lowercased())", spec,
                                                      status: .proposed, source: .boss, seen: 3)
        DemoTemplates.shared.add(template)
        return template
    }

    func updateChannelTemplate(_ templateID: String, change: ChannelTemplateChange,
                               sessionID: String) async throws -> ChannelTemplate {
        try await write()
        return try DemoTemplates.shared.update(templateID, change: change)
    }

    func deleteChannelTemplate(_ templateID: String, sessionID: String) async throws {
        try await write()
        DemoTemplates.shared.remove(templateID)
    }

    func proposeChannelTemplate(sessionID: String) async throws -> ChannelTemplate {
        try await write()
        switch ProcessInfo.processInfo.environment["HIBOSS_DEMO_BOT_PROPOSE"] {
        case "unavailable": throw ChannelTemplateError.unavailable
        case "daily_limit": throw ChannelTemplateError.dailyLimit
        case "nothing_repeats": throw ChannelTemplateError.nothingRepeats
        default: break
        }
        let template = DemoTrackedEventSpecs.proposal(variant: DemoBotChannel.variant)
        DemoTemplates.shared.add(template)
        return template
    }

    func channelTemplateShapes(sessionID: String) async throws -> [TemplateShape] {
        try await Task.sleep(for: .milliseconds(200))
        let sparse = ProcessInfo.processInfo.environment["HIBOSS_DEMO_BOT_PROPOSE"] == "nothing_repeats"
        return sparse ? DemoTrackedEventSpecs.sparseShapes : DemoTrackedEventSpecs.shapes(variant: DemoBotChannel.variant)
    }

    func canConfirmChannelTemplates() async throws -> Bool { !DemoTemplates.isViewer }

    /// Writes take a moment (so the spinner shows) and a viewer may not make them.
    private func write() async throws {
        try await Task.sleep(for: .milliseconds(400))
        if DemoTemplates.isViewer { throw ChannelTemplateError.forbidden }
    }
}
