// The demo tracked events' data: each variant's templates, the suggestion Suggest returns, and the
// recent message shapes for "Write one by hand". Titles and fields match DemoBotMessages; all
// values are synthetic. Exports DemoTrackedEventSpecs. Dependencies: Foundation, HibossKit.

import Foundation
import HibossKit

enum DemoTrackedEventSpecs {
    private static let day: TimeInterval = 86_400

    static func template(_ id: String, _ spec: TemplateSpec, status: ChannelTemplate.Status,
                         source: ChannelTemplate.Source = .ai, seen: Int, age: TimeInterval = 0) -> ChannelTemplate {
        let time = Date().addingTimeInterval(-age).ISO8601Format()
        return ChannelTemplate(id: id, name: spec.name, status: status, source: source, spec: spec,
                               createdAt: time, updatedAt: time, seen: seen)
    }

    static let deploys = TemplateSpec(
        name: "Deploys", match: .init(titlePrefix: "Deploy finished", fields: ["service", "build", "duration", "region"]),
        identity: ["service", "build"], series: "service", value: .init(field: "duration", unit: "s"),
        columns: ["service", "build", "duration"])
    static let failed = TemplateSpec(
        name: "Failed deploys", match: .init(titlePrefix: "Deploy failed", fields: ["service", "build"]),
        identity: ["service", "build"], series: "service", columns: ["service", "build"])
    static let rollbacks = TemplateSpec(
        name: "Rollbacks", match: .init(titlePrefix: "Rollback started", fields: ["service", "from", "to"]),
        identity: ["service", "to"], series: "service", columns: ["service", "from", "to"])
    static let health = TemplateSpec(
        name: "Health checks", match: .init(titlePrefix: "Health check", fields: ["service", "status"]),
        series: "service", columns: ["service", "status"])
    static let invoices = TemplateSpec(
        name: "Invoices", match: .init(titlePrefix: "Invoice paid", fields: ["customer", "plan", "amount", "invoice"]),
        identity: ["invoice"], series: "plan", value: .init(field: "amount", unit: "$", decimals: 2),
        columns: ["customer", "plan", "amount"])
    static let refunds = TemplateSpec(
        name: "Refunds", match: .init(titlePrefix: "Refund issued", fields: ["customer", "amount"]),
        value: .init(field: "amount", unit: "$", decimals: 2), columns: ["customer", "amount"])

    static func templates(variant: String?) -> [ChannelTemplate] {
        switch variant {
        case "alerts": []
        case "billing":
            [template(DemoBotMessages.invoices, invoices, status: .active, seen: 27, age: 3 * day),
             template("tpl-refunds", refunds, status: .proposed, seen: 3, age: 1800)]
        case "counts":
            [template(DemoBotMessages.failed, failed, status: .active, seen: 3, age: 4 * day),
             template(DemoBotMessages.deploys, deploys, status: .disabled, seen: 14, age: 4 * day)]
        case "quiet":
            [template(DemoBotMessages.deploys, deploys, status: .active, seen: 0, age: 6 * day)]
        default:
            [template(DemoBotMessages.deploys, deploys, status: .active, seen: 14, age: 3 * day),
             template(DemoBotMessages.failed, failed, status: .active, seen: 3, age: 3 * day),
             template("tpl-rollbacks", rollbacks, status: .proposed, seen: 3, age: 2 * 3600),
             template("tpl-health", health, status: .disabled, seen: 0, age: 4 * day)]
        }
    }

    /// What Suggest finds: the most frequent shape no template covers yet.
    static func proposal(variant: String?) -> ChannelTemplate {
        let spec = variant == "billing"
            ? TemplateSpec(name: "Card declines", match: .init(titlePrefix: "Card declined", fields: ["customer", "plan"]),
                           series: "plan", columns: ["customer", "plan"])
            : TemplateSpec(name: "Deploy starts", match: .init(titlePrefix: "Deploy started",
                                                               fields: ["service", "build", "mode", "version"]),
                           identity: ["service", "build"], series: "service", columns: ["service", "build", "version"])
        return template("tpl-suggested-\(UUID().uuidString.prefix(6).lowercased())", spec, status: .proposed, seen: 4)
    }

    private static func shape(_ prefix: String, _ title: String, _ fields: [(String, String)], count: Int) -> TemplateShape {
        TemplateShape(titlePrefix: prefix, labels: fields.map(\.0).sorted(), count: count,
                      example: TemplateExample(title: title, fields: fields.map { .init(name: $0.0, value: $0.1) }))
    }

    static func shapes(variant: String?) -> [TemplateShape] {
        if variant == "billing" {
            return [shape("Invoice paid", "Invoice paid", [("customer", "Acme Studio"), ("plan", "Pro"),
                                                           ("amount", "$49.00"), ("invoice", "INV-20418")], count: 27),
                    shape("Card declined", "Card declined", [("customer", "Northwind Labs"), ("plan", "Team")], count: 4),
                    shape("Refund issued", "Refund issued", [("customer", "Blue Fern Co."), ("amount", "$9.00")], count: 3)]
        }
        return [shape("Deploy started", "Deploy started", [("service", "api"), ("build", "#1288"), ("mode", "blue-green"),
                                                           ("version", "2.4.0")], count: 15),
                shape("Deploy finished", "Deploy finished | api | 42 s", [("service", "api"), ("build", "#1287"),
                                                                          ("duration", "42 s"), ("region", "eu-west")], count: 14),
                shape("Deploy failed", "Deploy failed", [("service", "web"), ("build", "#1281")], count: 3),
                shape("Rollback started", "Rollback started", [("service", "api"), ("from", "#1284"), ("to", "#1283")], count: 3)]
    }

    /// Suggest found nothing: the closest shape appeared only twice.
    static var sparseShapes: [TemplateShape] {
        [shape("Deploy rolled back", "Deploy rolled back", [("service", "api"), ("from", "#1287"), ("to", "#1286")], count: 2),
         shape("Deploy started", "Deploy started", [("service", "api"), ("build", "#1288")], count: 1)]
    }
}
