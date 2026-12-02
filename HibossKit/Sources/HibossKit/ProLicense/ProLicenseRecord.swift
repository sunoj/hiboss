// Domain types for a boss's HiBoss Pro lifetime license record and status.
// Exports: ProLicenseSource, ProLicenseRecord, and ProLicenseStatus.
// Dependencies: Foundation and ISODate.

import Foundation

public enum ProLicenseSource: String, Codable, Equatable, Sendable {
    case appStore = "app_store"
    case licenseKey = "license_key"
}

public struct ProLicenseRecord: Codable, Equatable, Sendable {
    public let plan: String
    public let source: ProLicenseSource
    public let purchasedAt: String
    public let productId: String?
    public let transactionId: String?
    public let licenseKey: String?
    public let licenseId: String?

    public init(
        plan: String = ProLicenseCatalog.planID,
        source: ProLicenseSource,
        purchasedAt: String,
        productId: String? = nil,
        transactionId: String? = nil,
        licenseKey: String? = nil,
        licenseId: String? = nil
    ) {
        self.plan = plan
        self.source = source
        self.purchasedAt = purchasedAt
        self.productId = productId
        self.transactionId = transactionId
        self.licenseKey = licenseKey
        self.licenseId = licenseId
    }

    public var purchasedDate: Date? {
        ISODate.parse(purchasedAt)
    }

    enum CodingKeys: String, CodingKey {
        case plan, source
        case purchasedAt = "purchased_at"
        case productId = "product_id"
        case transactionId = "transaction_id"
        case licenseKey = "license_key"
        case licenseId = "license_id"
    }
}

public enum ProLicenseStatus: Equatable, Sendable {
    case free
    case pro(ProLicenseRecord)

    public var isPro: Bool {
        if case .pro = self { return true }
        return false
    }

    public var record: ProLicenseRecord? {
        if case let .pro(record) = self { return record }
        return nil
    }
}
