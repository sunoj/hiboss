// Channel templates ("tracked events") on an integration channel: list, create, update (activating
// echoes `if_updated_at`), delete, propose and the recent message shapes, all under
// /api/sessions/:id/templates. HTTP failures become ChannelTemplateError by status and `reason`.
// Exports ChannelTemplateServing, ChannelTemplateChange and the HibossAPI calls.
// Dependencies: HibossAPI request helpers, ChannelTemplate, ChannelTemplateError.

import Foundation

/// What a PUT changes. Activating always carries the template's `updated_at`, verbatim.
public struct ChannelTemplateChange: Encodable, Equatable, Sendable {
    public let spec: TemplateSpec?
    public let status: ChannelTemplate.Status?
    public let ifUpdatedAt: String?

    public init(spec: TemplateSpec? = nil, status: ChannelTemplate.Status? = nil, ifUpdatedAt: String? = nil) {
        self.spec = spec
        self.status = status
        self.ifUpdatedAt = ifUpdatedAt
    }

    /// Confirm (or turn on) `template`, optionally with an edited spec; 409 `changed` if it moved on.
    public static func activate(_ template: ChannelTemplate, spec: TemplateSpec? = nil) -> ChannelTemplateChange {
        ChannelTemplateChange(spec: spec, status: .active, ifUpdatedAt: template.updatedAt)
    }

    public static let disable = ChannelTemplateChange(status: .disabled)

    private enum CodingKeys: String, CodingKey { case spec, status, ifUpdatedAt = "if_updated_at" }
}

public protocol ChannelTemplateServing: Sendable {
    func channelTemplates(sessionID: String) async throws -> [ChannelTemplate]
    /// Creates a suggestion (status "proposed", source "boss").
    func createChannelTemplate(_ spec: TemplateSpec, sessionID: String) async throws -> ChannelTemplate
    func updateChannelTemplate(_ templateID: String, change: ChannelTemplateChange,
                               sessionID: String) async throws -> ChannelTemplate
    /// Deletes the template and its records.
    func deleteChannelTemplate(_ templateID: String, sessionID: String) async throws
    func proposeChannelTemplate(sessionID: String) async throws -> ChannelTemplate
    func channelTemplateShapes(sessionID: String) async throws -> [TemplateShape]
    /// True for a boss with role admin or manager: only they confirm, edit or turn off.
    func canConfirmChannelTemplates() async throws -> Bool
}

extension HibossAPI: ChannelTemplateServing {
    public func channelTemplates(sessionID: String) async throws -> [ChannelTemplate] {
        struct Body: Decodable { let templates: [ChannelTemplate] }
        return try await templateRequest(Body.self, "GET", templatesURL(sessionID)).templates
    }

    public func createChannelTemplate(_ spec: TemplateSpec, sessionID: String) async throws -> ChannelTemplate {
        struct Body: Encodable { let spec: TemplateSpec }
        return try await templateRequest(ChannelTemplate.self, "POST", templatesURL(sessionID), body: Body(spec: spec))
    }

    public func updateChannelTemplate(_ templateID: String, change: ChannelTemplateChange,
                                      sessionID: String) async throws -> ChannelTemplate {
        try await templateRequest(ChannelTemplate.self, "PUT",
                                  templatesURL(sessionID).appendingPathComponent(templateID), body: change)
    }

    public func deleteChannelTemplate(_ templateID: String, sessionID: String) async throws {
        _ = try await templateData("DELETE", templatesURL(sessionID).appendingPathComponent(templateID), body: nil)
    }

    public func proposeChannelTemplate(sessionID: String) async throws -> ChannelTemplate {
        try await templateRequest(ChannelTemplate.self, "POST",
                                  templatesURL(sessionID).appendingPathComponent("propose"))
    }

    public func channelTemplateShapes(sessionID: String) async throws -> [TemplateShape] {
        struct Body: Decodable { let shapes: [TemplateShape] }
        return try await templateRequest(Body.self, "GET",
                                         templatesURL(sessionID).appendingPathComponent("shapes")).shapes
    }

    public func canConfirmChannelTemplates() async throws -> Bool {
        let role = try await fetchBossIdentity().role
        return role == "admin" || role == "manager"
    }

    private func templatesURL(_ sessionID: String) -> URL {
        config.serverURL.appending(path: "api/sessions").appendingPathComponent(sessionID)
            .appendingPathComponent("templates")
    }

    private func templateRequest<T: Decodable>(_ type: T.Type, _ method: String, _ url: URL,
                                               body: (any Encodable)? = nil) async throws -> T {
        let data = try await templateData(method, url, body: body)
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw HibossAPIError.decodingFailed(context: "tracked events",
                                                body: String(data: data, encoding: .utf8) ?? "<non-text>")
        }
    }

    private func templateData(_ method: String, _ url: URL, body: (any Encodable)?) async throws -> Data {
        var request = authorizedRequest(url: url, method: method)
        if let body { request.httpBody = try JSONEncoder().encode(body) }
        let (data, response) = try await session.data(for: request)
        do {
            try await validate(response)
        } catch let HibossAPIError.requestFailed(status, _) {
            throw ChannelTemplateError(status: status, body: data)
        }
        return data
    }
}
