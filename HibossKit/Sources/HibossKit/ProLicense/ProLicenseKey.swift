// Offline Ed25519-signed license key parsing, verification, and activation link decoding.
// Exports: ProLicenseKeyPayload, ProLicenseKeyError, and ProLicenseKeyVerifier.
// Dependencies: CryptoKit, Foundation, ProLicenseCatalog, and ISODate.

import CryptoKit
import Foundation

public struct ProLicenseKeyPayload: Codable, Equatable, Sendable {
    public let v: Int
    public let id: String
    public let plan: String
    public let issuedAt: String

    public init(v: Int = 1, id: String, plan: String = ProLicenseCatalog.planID, issuedAt: String) {
        self.v = v
        self.id = id
        self.plan = plan
        self.issuedAt = issuedAt
    }

    enum CodingKeys: String, CodingKey {
        case v, id, plan
        case issuedAt = "issued_at"
    }
}

public enum ProLicenseKeyError: Error, LocalizedError, Equatable, Sendable {
    case invalidFormat
    case unsupportedVersion
    case unsupportedPlan
    case invalidSignature
    case verifyingKeyNotConfigured

    public var errorDescription: String? {
        switch self {
        case .invalidFormat:
            kitL("Enter a valid HiBoss Pro license key.")
        case .unsupportedVersion:
            kitL("This license key version is not supported. Update HiBoss and try again.")
        case .unsupportedPlan:
            kitL("This license key is not valid for HiBoss Pro.")
        case .invalidSignature:
            kitL("This license key could not be verified.")
        case .verifyingKeyNotConfigured:
            kitL("This build is not configured to verify offline license keys.")
        }
    }
}

public enum ProLicenseKeyVerifier {
    public static let prefix = "HIBOSS-PRO-"

    /// Normalizes a pasted license key or `hiboss://activate?key=...` link into the bare key.
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let fromLink = parseActivationLink(url) {
            return fromLink
        }
        return trimmed.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// Extracts the license key from `hiboss://activate?key=HIBOSS-PRO-...`.
    public static func parseActivationLink(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "hiboss",
              url.host()?.lowercased() == "activate",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawKey = components.queryItems?.first(where: { $0.name == "key" })?.value else {
            return nil
        }
        let cleaned = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Verifies an Ed25519-signed license key offline against a 32-byte raw public key.
    public static func verify(
        _ rawKey: String,
        publicKeyData: Data?
    ) -> Result<ProLicenseKeyPayload, ProLicenseKeyError> {
        let key = normalize(rawKey)
        guard key.hasPrefix(prefix) else { return .failure(.invalidFormat) }
        let body = String(key.dropFirst(prefix.count))
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .failure(.invalidFormat) }

        let payloadSegment = String(parts[0])
        let signatureSegment = String(parts[1])
        guard let payloadData = ProLicenseCatalog.decodeBase64Flexible(payloadSegment),
              let signatureData = ProLicenseCatalog.decodeBase64Flexible(signatureSegment),
              signatureData.count == 64 else {
            return .failure(.invalidFormat)
        }

        guard let publicKeyData,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else {
            return .failure(.verifyingKeyNotConfigured)
        }

        guard publicKey.isValidSignature(signatureData, for: Data(payloadSegment.utf8)) else {
            return .failure(.invalidSignature)
        }

        guard let payload = try? JSONDecoder().decode(ProLicenseKeyPayload.self, from: payloadData) else {
            return .failure(.invalidFormat)
        }
        guard payload.v == 1 else { return .failure(.unsupportedVersion) }
        guard payload.plan == ProLicenseCatalog.planID else { return .failure(.unsupportedPlan) }
        guard !payload.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ISODate.parse(payload.issuedAt) != nil else {
            return .failure(.invalidFormat)
        }
        return .success(payload)
    }

}
