// Synthetic tracked-event fixtures for the template tests: deploy-bot's "Deploys" spec and
// template JSON exactly as the server writes them, three recent deploy messages and billing-bot's
// invoice shape. Made-up bots only. Exports ChannelTemplateFixtures. Dependencies: HibossKit.

import Foundation
@testable import HibossKit

enum ChannelTemplateFixtures {
    static let deploysSpecJSON = #"{"version":1,"name":"Deploys","match":{"titlePrefix":"Deploy finished","fields":["service","build","duration","region"]},"title":{"separators":[" | "],"names":["_","service","duration"]},"identity":["service","build"],"series":"service","value":{"field":"duration","unit":"s","decimals":0},"columns":["service","build","duration"]}"#

    static let deploysTemplateJSON = #"{"id":"tpl-deploys","name":"Deploys","status":"proposed","source":"ai","spec":\#(deploysSpecJSON),"created_at":"2026-12-01T10:02:00.000Z","updated_at":"2026-12-01 10:02:07","seen":14}"#

    static func deploy(_ service: String, _ build: String, _ seconds: Int, minutesAgo: Double) -> TemplateExample {
        TemplateExample(title: "Deploy finished | \(service) | \(seconds) s",
                        fields: [.init(name: "service", value: service), .init(name: "build", value: build),
                                 .init(name: "duration", value: "\(seconds) s"), .init(name: "region", value: "eu-west")],
                        time: Date(timeIntervalSince1970: 1_764_583_200 - minutesAgo * 60))
    }

    static let deploys = [deploy("api", "#1287", 42, minutesAgo: 8), deploy("web", "#1286", 38, minutesAgo: 15),
                          deploy("worker", "#1285", 51, minutesAgo: 22), deploy("api", "#1284", 40, minutesAgo: 30)]

    static var deploysSpec: TemplateSpec {
        get throws { try JSONDecoder().decode(TemplateSpec.self, from: Data(deploysSpecJSON.utf8)) }
    }

    static var deploysTemplate: ChannelTemplate {
        get throws { try JSONDecoder().decode(ChannelTemplate.self, from: Data(deploysTemplateJSON.utf8)) }
    }

    static let invoiceShape = TemplateShape(
        titlePrefix: "Invoice paid", labels: ["amount", "customer", "invoice", "plan"], count: 27,
        example: TemplateExample(title: "Invoice paid", fields: [
            .init(name: "customer", value: "Acme Studio"), .init(name: "plan", value: "Pro"),
            .init(name: "amount", value: "$49.00"), .init(name: "invoice", value: "INV-20418")]))

    static func template(_ id: String, _ name: String, status: ChannelTemplate.Status,
                         updatedAt: String = "2026-12-01T09:00:00Z") throws -> ChannelTemplate {
        var spec = try deploysSpec
        spec.name = name
        return ChannelTemplate(id: id, name: name, status: status, source: .ai, spec: spec,
                               createdAt: "2026-12-01T08:00:00Z", updatedAt: updatedAt, seen: 3)
    }
}
