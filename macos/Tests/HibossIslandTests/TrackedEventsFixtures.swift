// Synthetic tracked events for the Mac tests and renders, from the made-up bots: deploy-bot (Deploys
// active, Failed deploys active and count-only, Rollouts suggested, Health checks off) and
// billing-bot (Invoices active, Refund issued suggested), plus a stub template service.
// Synthetic values only. Dependencies: Foundation, HibossKit, BotChannelFixtures.

import Foundation
import HibossKit

enum TrackedEventsFixtures {
    private typealias Fx = BotChannelFixtures

    static func template(_ id: String, _ name: String, _ status: ChannelTemplate.Status, spec: TemplateSpec,
                         seen: Int, at time: String = "2026-11-30T10:02:00Z") -> ChannelTemplate {
        var named = spec
        named.name = name
        return ChannelTemplate(id: id, name: name, status: status, source: status == .proposed ? .ai : .boss,
                               spec: named, createdAt: time, updatedAt: time, seen: seen)
    }

    static let deploysSpec = TemplateSpec(
        name: "Deploys", match: .init(titlePrefix: "Deploy finished", fields: ["service", "build", "duration", "region"]),
        identity: ["service", "build"], series: "service", value: .init(field: "duration", unit: "s", decimals: 0),
        columns: ["service", "build", "duration"])

    static let failedSpec = TemplateSpec(
        name: "Failed deploys", match: .init(titlePrefix: "Deploy failed", fields: ["service", "build"]),
        series: "service", columns: ["service", "build"])

    static let rolloutsSpec = TemplateSpec(
        name: "Slow rollouts", match: .init(titlePrefix: "Rollout slow", fields: ["service"]), columns: ["service"])

    static let healthSpec = TemplateSpec(
        name: "Health checks", match: .init(titlePrefix: "Health check", fields: ["service", "status"]),
        series: "service", columns: ["service", "status"])

    static let invoicesSpec = TemplateSpec(
        name: "Invoices", match: .init(titlePrefix: "Invoice paid", fields: ["customer", "plan", "amount", "invoice"]),
        identity: ["invoice"], series: "plan", value: .init(field: "amount", unit: "$", decimals: 2),
        columns: ["customer", "plan", "amount"])

    static let refundsSpec = TemplateSpec(
        name: "Refunds", match: .init(titlePrefix: "Refund issued", fields: ["customer", "amount"]),
        value: .init(field: "amount", unit: "$", decimals: 2), columns: ["customer", "amount"])

    static var deployTemplates: [ChannelTemplate] {
        [template(Fx.deploys, "Deploys", .active, spec: deploysSpec, seen: 14, at: "2026-11-27T09:00:00Z"),
         template(Fx.failed, "Failed deploys", .active, spec: failedSpec, seen: 3, at: "2026-11-27T09:05:00Z"),
         template("tpl-rollouts", "Slow rollouts", .proposed, spec: rolloutsSpec, seen: 3),
         template("tpl-health", "Health checks", .disabled, spec: healthSpec, seen: 0, at: "2026-11-27T16:00:00Z")]
    }

    static var billingTemplates: [ChannelTemplate] {
        [template(Fx.invoices, "Invoices", .active, spec: invoicesSpec, seen: 27, at: "2026-11-26T08:00:00Z"),
         template("tpl-refunds", "Refunds", .proposed, spec: refundsSpec, seen: 3)]
    }

    /// Deploys or Invoices as a fresh suggestion, for the proposal renders.
    static func suggestion(billing: Bool) -> ChannelTemplate {
        billing ? template(Fx.invoices, "Invoices", .proposed, spec: invoicesSpec, seen: 27)
            : template(Fx.deploys, "Deploys", .proposed, spec: deploysSpec, seen: 14)
    }

    /// Deploys with the title split at " | " and its parts named, for the title-parts render.
    static var deploysWithTitleParts: ChannelTemplate {
        var spec = deploysSpec
        spec.title = .init(separators: [" | "], names: ["_", "service", "title part 3"])
        return template(Fx.deploys, "Deploys", .active, spec: spec, seen: 14, at: "2026-11-27T09:00:00Z")
    }
}

/// Answers from a fixed list; Suggest fails as `proposeError` says; shapes are recent card shapes.
final class StubTemplateService: ChannelTemplateServing, @unchecked Sendable {
    var templates: [ChannelTemplate]
    var canConfirm: Bool
    var proposeError: ChannelTemplateError = .unavailable
    var updateError: ChannelTemplateError?
    private(set) var changes: [ChannelTemplateChange] = []

    init(_ templates: [ChannelTemplate], canConfirm: Bool = true) {
        self.templates = templates
        self.canConfirm = canConfirm
    }

    func channelTemplates(sessionID: String) async throws -> [ChannelTemplate] { templates }
    func canConfirmChannelTemplates() async throws -> Bool { canConfirm }
    func proposeChannelTemplate(sessionID: String) async throws -> ChannelTemplate { throw proposeError }
    func channelTemplateShapes(sessionID: String) async throws -> [TemplateShape] { [] }

    func createChannelTemplate(_ spec: TemplateSpec, sessionID: String) async throws -> ChannelTemplate {
        TrackedEventsFixtures.template("tpl-new", spec.name, .proposed, spec: spec, seen: 0)
    }

    func updateChannelTemplate(_ templateID: String, change: ChannelTemplateChange,
                               sessionID: String) async throws -> ChannelTemplate {
        changes.append(change)
        if let updateError { throw updateError }
        guard let index = templates.firstIndex(where: { $0.id == templateID }) else { throw ChannelTemplateError.notFound }
        let old = templates[index]
        let updated = ChannelTemplate(id: old.id, name: old.name, status: change.status ?? old.status, source: old.source,
                                      spec: change.spec ?? old.spec, createdAt: old.createdAt,
                                      updatedAt: "2026-11-30T15:00:00Z", seen: old.seen)
        templates[index] = updated
        return updated
    }

    func deleteChannelTemplate(_ templateID: String, sessionID: String) async throws {
        templates.removeAll { $0.id == templateID }
    }
}
