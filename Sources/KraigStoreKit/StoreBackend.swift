import Foundation

/// What an app store needs from StoreKit. `StoreKitBackend` talks to the App Store.
/// `FakeStoreBackend` stands in for tests and previews.
///
/// Offer codes are not strings this protocol accepts. Call ``presentOfferCodeRedemption()``
/// so Apple's sheet collects the code. A redeemed code shows up like any other purchase:
/// the transaction observer runs, then ``currentEntitlements()`` includes the product,
/// and ``sync()`` restores it later.
@MainActor
public protocol StoreBackend: AnyObject {
    /// Loads the products for ids the app owns. The kit does not keep a product catalog.
    func products(for ids: [String]) async throws -> [StoreProductInfo]

    /// Buys and finishes a verified transaction. `.purchased` is only a verified purchase.
    /// `.pending` is Ask to Buy. `.cancelled` is the user backing out.
    /// Throws ``StoreError/unavailable`` when the store cannot be reached.
    func purchase(_ id: String) async throws -> StorePurchaseOutcome

    /// Product ids from verified current entitlements, skipping revoked transactions.
    func currentEntitlements() async -> Set<String>

    /// Restore purchases. The real backend calls `AppStore.sync()`.
    func sync() async throws

    /// Calls `onChange` when a transaction arrives outside `purchase` (Ask to Buy approval,
    /// a refund, a purchase on another device, or a redeemed offer code).
    /// The returned task runs until cancelled. Cancel it when the store goes away.
    @available(*, deprecated, message: "Use observeTransactions(_:) that receives a StoreTransactionUpdate.")
    func observeTransactions(_ onChange: @escaping @MainActor () async -> Void) -> Task<Void, Never>?

    /// Same updates as the closure with no arguments, plus the product, transaction, and whether it was revoked or expired.
    /// Unverified transactions are not passed here. They go to ``setUnverifiedHandler(_:)``.
    func observeTransactions(_ onUpdate: @escaping @MainActor (StoreTransactionUpdate) async -> Void) -> Task<Void, Never>?

    /// Receives transactions StoreKit could not verify. The handler may record a non-fatal.
    /// The kit does not talk to Crashlytics.
    func setUnverifiedHandler(_ handler: @escaping @Sendable (UnverifiedTransactionEvent) -> Void)

    /// Presents Apple's offer-code sheet. Success means the sheet was presented, not that a
    /// code was redeemed. Redemptions arrive through ``observeTransactions(_:)`` and
    /// ``currentEntitlements()``.
    func presentOfferCodeRedemption() async throws
}

extension StoreBackend {
    public func observeTransactions(
        _ onUpdate: @escaping @MainActor (StoreTransactionUpdate) async -> Void
    ) -> Task<Void, Never>? {
        _ = onUpdate
        return nil
    }

    public func setUnverifiedHandler(_ handler: @escaping @Sendable (UnverifiedTransactionEvent) -> Void) {
        _ = handler
    }
}
