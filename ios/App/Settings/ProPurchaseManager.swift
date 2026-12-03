// StoreKit 2 manager for the HiBoss Pro non-consumable lifetime in-app purchase on iOS.
// Exports: ProPurchaseManager.
// Dependencies: StoreKit, Foundation, Combine, and HibossKit (ProLicenseStore, ProLicenseCatalog).

import Combine
import Foundation
import HibossKit
import StoreKit

@MainActor
final class ProPurchaseManager: ObservableObject {
    @Published private(set) var product: Product?
    @Published private(set) var isLoadingProduct = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published var errorMessage: String?
    @Published var statusNotice: String?

    private let proLicense: ProLicenseStore
    private let apiProvider: @MainActor () -> (any ProLicenseServing)?
    private var updatesTask: Task<Void, Never>?

    init(
        proLicense: ProLicenseStore,
        apiProvider: @escaping @MainActor () -> (any ProLicenseServing)?
    ) {
        self.proLicense = proLicense
        self.apiProvider = apiProvider
    }

    deinit {
        updatesTask?.cancel()
    }

    var displayPrice: String {
        product?.displayPrice ?? ProLicenseCatalog.salePriceUSD
    }

    /// Starts observing StoreKit 2 transaction updates and reconciles current entitlements.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await verification in Transaction.updates {
                guard let self else { return }
                await self.handle(verification)
            }
        }
        Task {
            await loadProduct()
            await refreshEntitlements()
        }
    }

    func loadProduct() async {
        guard product == nil, !isLoadingProduct else { return }
        isLoadingProduct = true
        defer { isLoadingProduct = false }
        if let fetched = try? await Product.products(for: [ProLicenseCatalog.appStoreProductID]).first {
            product = fetched
        }
    }

    func refreshEntitlements() async {
        for await verification in Transaction.currentEntitlements {
            await handle(verification)
        }
    }

    func purchase() async {
        guard !isPurchasing else { return }
        errorMessage = nil
        statusNotice = nil
        isPurchasing = true
        defer { isPurchasing = false }

        if product == nil {
            await loadProduct()
        }
        guard let product else {
            errorMessage = String(localized: "Purchase is currently unavailable. Please try again later.")
            return
        }

        do {
            let result = try await product.purchase()
            switch result {
            case let .success(verification):
                let unlocked = await handle(verification)
                if !unlocked {
                    errorMessage = String(localized: "The purchase could not be verified.")
                }
            case .userCancelled:
                break
            case .pending:
                statusNotice = String(localized: "Your purchase is pending approval.")
            @unknown default:
                break
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restore() async {
        guard !isRestoring else { return }
        errorMessage = nil
        statusNotice = nil
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        await refreshEntitlements()
        await proLicense.sync(api: apiProvider())

        if !proLicense.isPro {
            statusNotice = String(localized: "No previous Pro purchase was found.")
        }
    }

    @discardableResult
    private func handle(_ verification: VerificationResult<Transaction>) async -> Bool {
        guard case let .verified(transaction) = verification else {
            return false
        }
        guard transaction.productID == ProLicenseCatalog.appStoreProductID else {
            return false
        }
        if transaction.revocationDate == nil {
            await proLicense.recordAppStorePurchase(
                productId: transaction.productID,
                transactionId: String(transaction.id),
                purchasedAt: transaction.purchaseDate,
                api: apiProvider()
            )
            await transaction.finish()
            return true
        }
        await transaction.finish()
        return false
    }
}
