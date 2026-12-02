// Boss API client methods for syncing HiBoss Pro license status across devices.
// Exports: ProLicenseServing and HibossAPI conformance.
// Dependencies: Foundation URLSession, HibossAPI, and ProLicenseRecord.

import Foundation

public protocol ProLicenseServing: Sendable {
    func fetchProLicense() async throws -> ProLicenseRecord?
    func saveProLicense(_ record: ProLicenseRecord) async throws -> ProLicenseRecord
}

extension HibossAPI: ProLicenseServing {
    public func fetchProLicense() async throws -> ProLicenseRecord? {
        let endpoint = apiURL.appendingPathComponent("me").appendingPathComponent("license")
        let request = authorizedRequest(url: endpoint, method: "GET")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 {
            return nil
        }
        try await validate(response)
        return try decoder.decode(ProLicenseEnvelope.self, from: data).license
    }

    public func saveProLicense(_ record: ProLicenseRecord) async throws -> ProLicenseRecord {
        let endpoint = apiURL.appendingPathComponent("me").appendingPathComponent("license")
        var request = authorizedRequest(url: endpoint, method: "PUT")
        request.httpBody = try JSONEncoder().encode(record)
        let data = try await validatedData(for: request)
        guard let saved = try decoder.decode(ProLicenseEnvelope.self, from: data).license else {
            throw HibossAPIError.invalidResponse
        }
        return saved
    }
}

private struct ProLicenseEnvelope: Decodable {
    let license: ProLicenseRecord?
}
