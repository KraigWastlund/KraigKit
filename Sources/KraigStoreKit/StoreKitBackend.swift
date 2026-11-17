import Foundation
import KraigLogging
import StoreKit
#if os(iOS)
import UIKit
#endif

/// StoreKit 2 backend. Product ids belong to the app.
///
/// Verified transactions are finished. Current entitlements ignore revoked transactions.
/// Offer-code redemptions are not returned by the sheet. They arrive on `Transaction.updates`
/// and are finished here, then the observer asks the app to re-read entitlements.
/// Restore calls `AppStore.sync()`, which includes codes redeemed earlier.
@MainActor
public final class StoreKitBackend: StoreBackend {
    private var loaded: [String: Product] = [:]
    private let log: Log?

    /// - Parameter log: Receives outcome words only (purchased, pending, cancelled, offline, failed).
    ///   Product ids, receipts, and transaction identifiers are not written.
    public init(log: Log? = nil) {
        self.log = log
    }

    public func products(for ids: [String]) async throws -> [StoreProductInfo] {
        do {
            let products = try await Product.products(for: ids)
            for product in products {
                loaded[product.id] = product
            }
            log?.info("store products loaded \(products.count)", category: "store")
            return products.map {
                StoreProductInfo(id: $0.id, displayName: $0.displayName, displayPrice: $0.displayPrice)
            }
        } catch {
            throw Self.mapped(error, log: log, offline: "store products offline", failed: "store products failed")
        }
    }

    public func purchase(_ id: String) async throws -> StorePurchaseOutcome {
        let product = try await product(for: id)
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch {
            throw Self.mapped(error, log: log, offline: "store purchase offline", failed: "store purchase failed")
        }
        switch result {
        case .success(let verification):
            let transaction = try StoreVerification.verified(verification)
            await transaction.finish()
            log?.info("store purchase purchased", category: "store")
            return .purchased(productID: transaction.productID)
        case .pending:
            log?.info("store purchase pending", category: "store")
            return .pending
        case .userCancelled:
            log?.info("store purchase cancelled", category: "store")
            return .cancelled
        @unknown default:
            log?.info("store purchase cancelled", category: "store")
            return .cancelled
        }
    }

    public func currentEntitlements() async -> Set<String> {
        var ids: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard let transaction = try? StoreVerification.verified(result) else { continue }
            guard StoreVerification.isActiveEntitlement(revocationDate: transaction.revocationDate) else { continue }
            ids.insert(transaction.productID)
        }
        return ids
    }

    public func sync() async throws {
        do {
            try await AppStore.sync()
            log?.info("store sync restored", category: "store")
        } catch {
            throw Self.mapped(error, log: log, offline: "store sync offline", failed: "store sync failed")
        }
    }

    public func observeTransactions(_ onChange: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        let log = self.log
        return Task { @MainActor in
            for await result in Transaction.updates {
                if Task.isCancelled { break }
                if let transaction = try? StoreVerification.verified(result) {
                    await transaction.finish()
                    let active = StoreVerification.isActiveEntitlement(revocationDate: transaction.revocationDate)
                    log?.info("store transaction update active \(active)", category: "store")
                } else {
                    log?.info("store transaction update unverified", category: "store")
                }
                await onChange()
            }
        }
    }

    public func presentOfferCodeRedemption() async throws {
        #if os(iOS)
        guard let scene = Self.foregroundScene() else {
            log?.info("store offer-code unavailable", category: "store")
            throw StoreError.offerCodeUnavailable
        }
        do {
            try await AppStore.presentOfferCodeRedeemSheet(in: scene)
            log?.info("store offer-code presented", category: "store")
        } catch {
            log?.info("store offer-code failed", category: "store")
            throw error
        }
        #else
        log?.info("store offer-code unavailable", category: "store")
        throw StoreError.offerCodeUnavailable
        #endif
    }

    private func product(for id: String) async throws -> Product {
        if let cached = loaded[id] {
            return cached
        }
        let fetched = try await products(for: [id])
        guard fetched.contains(where: { $0.id == id }), let product = loaded[id] else {
            throw StoreError.unknownProduct
        }
        return product
    }

    private static func mapped(
        _ error: Error,
        log: Log?,
        offline: String,
        failed: String
    ) -> Error {
        if StoreVerification.isOffline(error) {
            log?.info("\(offline, privacy: .public)", category: "store")
            return StoreError.unavailable
        }
        log?.info("\(failed, privacy: .public)", category: "store")
        return error
    }

    #if os(iOS)
    private static func foregroundScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
    #endif
}
