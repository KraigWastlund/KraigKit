import Foundation
import KraigLogging
import StoreKit
#if os(iOS)
import UIKit
#endif

/// StoreKit 2 backend. Product ids belong to the app.
///
/// Verified transactions are finished. Current entitlements ignore revoked transactions.
/// Unverified transactions are omitted from entitlements, logged with the product id and
/// verification error, and delivered to ``setUnverifiedHandler(_:)``. The JWS and receipt
/// are not logged. Offer-code redemptions are not returned by the sheet. They arrive on
/// `Transaction.updates` and are finished here. Restore calls `AppStore.sync()`.
@MainActor
public final class StoreKitBackend: StoreBackend {
    private var loaded: [String: Product] = [:]
    private let log: Log?
    private var unverifiedHandler: @Sendable (UnverifiedTransactionEvent) -> Void

    /// - Parameters:
    ///   - log: Outcome lines, plus unverified product ids and verification errors.
    ///     Receipts, JWS payloads, and transaction identifiers are not written.
    ///   - onUnverified: Called when StoreKit cannot verify a transaction. The app may record a non-fatal.
    public init(
        log: Log? = nil,
        onUnverified: @escaping @Sendable (UnverifiedTransactionEvent) -> Void = { _ in }
    ) {
        self.log = log
        self.unverifiedHandler = onUnverified
    }

    public func setUnverifiedHandler(_ handler: @escaping @Sendable (UnverifiedTransactionEvent) -> Void) {
        unverifiedHandler = handler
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
            if StoreVerification.isUserCancelled(error) {
                log?.info("store purchase cancelled", category: "store")
                return .cancelled
            }
            throw Self.mapped(error, log: log, offline: "store purchase offline", failed: "store purchase failed")
        }
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                await transaction.finish()
                log?.info("store purchase purchased", category: "store")
                return .purchased(productID: transaction.productID)
            case .unverified(let transaction, let error):
                reportUnverified(productID: transaction.productID, transactionID: transaction.id, error: error)
                throw StoreError.failedVerification
            }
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
            switch result {
            case .verified(let transaction):
                guard StoreVerification.isActiveEntitlement(revocationDate: transaction.revocationDate) else { continue }
                ids.insert(transaction.productID)
            case .unverified(let transaction, let error):
                reportUnverified(productID: transaction.productID, transactionID: transaction.id, error: error)
            }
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

    @available(*, deprecated, message: "Use observeTransactions(_:) that receives a StoreTransactionUpdate.")
    public func observeTransactions(_ onChange: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        Task { @MainActor in
            for await result in Transaction.updates {
                if Task.isCancelled { break }
                _ = await self.acceptedUpdate(result)
                await onChange()
            }
        }
    }

    public func observeTransactions(
        _ onUpdate: @escaping @MainActor (StoreTransactionUpdate) async -> Void
    ) -> Task<Void, Never>? {
        Task { @MainActor in
            for await result in Transaction.updates {
                if Task.isCancelled { break }
                if let update = await self.acceptedUpdate(result) {
                    await onUpdate(update)
                }
            }
        }
    }

    private func acceptedUpdate(_ result: VerificationResult<Transaction>) async -> StoreTransactionUpdate? {
        switch result {
        case .verified(let transaction):
            await transaction.finish()
            let update = StoreTransactionUpdate(
                productID: transaction.productID,
                transactionID: transaction.id,
                revoked: transaction.revocationDate != nil,
                expired: StoreVerification.isExpired(expirationDate: transaction.expirationDate, now: Date())
            )
            log?.info("store transaction update active \(update.isActive)", category: "store")
            return update
        case .unverified(let transaction, let error):
            reportUnverified(productID: transaction.productID, transactionID: transaction.id, error: error)
            return nil
        }
    }

    private func reportUnverified(
        productID: String,
        transactionID: UInt64?,
        error: VerificationResult<Transaction>.VerificationError
    ) {
        log?.error(StoreVerification.unverifiedMessage(productID: productID, error: error), category: "store")
        unverifiedHandler(
            UnverifiedTransactionEvent(
                productID: productID,
                transactionID: transactionID,
                verificationError: error
            )
        )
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
