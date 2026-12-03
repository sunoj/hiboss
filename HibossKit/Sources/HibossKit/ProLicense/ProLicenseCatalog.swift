// Shared HiBoss Pro product identifiers, pricing copy, and deployment-configurable keys.
// Exports: ProLicenseCatalog.
// Dependencies: Foundation Bundle and URL.

import Foundation

public enum ProLicenseCatalog {
    public static let planID = "pro_lifetime"
    public static let appStoreProductID = "ai.hiboss.app.pro.lifetime"
    public static let regularPriceUSD = "$3.99"
    public static let salePriceUSD = "$1.99"
    public static let discountPercent = 50

    public static let defaultCheckoutURL = URL(string: "https://license.hiboss.org/checkout")!
    public static let infoPlistCheckoutURLKey = "HIBOSS_PRO_CHECKOUT_URL"
    public static let infoPlistPublicKeyKey = "HIBOSS_PRO_PUBLIC_KEY"

    /// Optional compiled fallback Ed25519 raw 32-byte public key (standard base64 or base64url).
    /// Release builds can also inject `HIBOSS_PRO_PUBLIC_KEY` in Info.plist.
    public static let embeddedPublicKeyBase64 = ""

    public static func checkoutURL(bundle: Bundle = .main) -> URL {
        if let raw = bundle.object(forInfoDictionaryKey: infoPlistCheckoutURLKey) as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed),
               let scheme = url.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                return url
            }
        }
        return defaultCheckoutURL
    }

    public static func verifyingPublicKeyData(bundle: Bundle = .main) -> Data? {
        let candidates = [
            bundle.object(forInfoDictionaryKey: infoPlistPublicKeyKey) as? String,
            embeddedPublicKeyBase64,
        ]
        for candidate in candidates {
            guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let data = decodeBase64Flexible(raw),
                  data.count == 32 else {
                continue
            }
            return data
        }
        return nil
    }

    static func decodeBase64Flexible(_ string: String) -> Data? {
        var normalized = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder == 2 { normalized += "==" }
        else if remainder == 3 { normalized += "=" }
        else if remainder == 1 { return nil }
        return Data(base64Encoded: normalized)
    }
}
