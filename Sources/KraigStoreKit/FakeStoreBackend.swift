import Foundation
import KraigLogging
import StoreKit

/// In-memory store for tests and SwiftUI previews. It does not contact StoreKit.
///
/// Script a purchase outcome, mark the store offline, or grant an entitlement the way a
/// redeemed offer code arrives: ``presentOfferCodeRedemption()`` then the transaction observer.
@MainActor
public final class FakeStoreBackend: StoreBackend {
    private struct Record {
        var info: StoreProductInfo
        var entitled: Bool
        var revoked: Bool
        var expired: Bool
    }

    private var records: [String: Record] = [:]
    private var scripted: [String: Result<StorePurchaseOutcome, StoreError>] = [:]
    private var legacyObservers: [UUID: @MainActor () async -> Void] = [:]
    private var detailObservers: [UUID: @MainActor (StoreTransactionUpdate) async -> Void] = [:]
    private var unverifiedHandler: @Sendable (UnverifiedTransactionEvent) -> Void
    private var offline = false
    private let log: Log?

    /// When set, presenting the offer-code sheet grants this product and notifies observers.
    /// When nil, the sheet is recorded as presented and nothing is granted (the person dismissed it).
    public var redeemedProductID: String?
    /// When set, ``presentOfferCodeRedemption()`` throws this instead of granting.
    public var offerCodeError: StoreError?
    /// When set, ``sync()`` throws this. Entitlements are left as they are.
    public var syncError: StoreError?

    public private(set) var offerCodePresentationCount = 0
    public private(set) var syncCount = 0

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

    /// Adds a catalog row. `entitled` and `revoked` describe ownership before any purchase.
    /// A revoked row is omitted from ``currentEntitlements()``.
    public func setProduct(
        _ info: StoreProductInfo,
        entitled: Bool = false,
        revoked: Bool = false
    ) {
        records[info.id] = Record(info: info, entitled: entitled, revoked: revoked, expired: false)
    }

    /// The next ``purchase(_:)`` for this id returns or throws `result` instead of succeeding.
    /// That purchase consumes the script. The purchase after it uses the default success path.
    public func setPurchaseResult(_ result: Result<StorePurchaseOutcome, StoreError>, for productID: String) {
        scripted[productID] = result
    }

    public func setOffline(_ offline: Bool) {
        self.offline = offline
    }

    public func products(for ids: [String]) async throws -> [StoreProductInfo] {
        if offline {
            log?.info("store products offline", category: "store")
            throw StoreError.unavailable
        }
        let found = ids.compactMap { records[$0]?.info }
        log?.info("store products loaded \(found.count)", category: "store")
        return found
    }

    public func purchase(_ id: String) async throws -> StorePurchaseOutcome {
        if offline {
            log?.info("store purchase offline", category: "store")
            throw StoreError.unavailable
        }
        guard records[id] != nil else {
            log?.info("store purchase failed", category: "store")
            throw StoreError.unknownProduct
        }
        if let scripted = scripted.removeValue(forKey: id) {
            switch scripted {
            case .success(let outcome):
                apply(outcome, purchasedID: id)
                logOutcome(outcome)
                return outcome
            case .failure(let error):
                if error == .unavailable {
                    log?.info("store purchase offline", category: "store")
                } else {
                    log?.info("store purchase failed", category: "store")
                }
                throw error
            }
        }
        records[id]?.entitled = true
        records[id]?.revoked = false
        log?.info("store purchase purchased", category: "store")
        return .purchased(productID: id)
    }

    public func currentEntitlements() async -> Set<String> {
        Set(records.values.compactMap { record in
            guard record.entitled, !record.revoked, !record.expired else { return nil }
            return record.info.id
        })
    }

    public func sync() async throws {
        syncCount += 1
        if offline {
            log?.info("store sync offline", category: "store")
            throw StoreError.unavailable
        }
        if let syncError {
            log?.info("store sync failed", category: "store")
            throw syncError
        }
        log?.info("store sync restored", category: "store")
    }

    @available(*, deprecated, message: "Use observeTransactions(_:) that receives a StoreTransactionUpdate.")
    public func observeTransactions(_ onChange: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        let id = UUID()
        legacyObservers[id] = onChange
        return Task { @MainActor [weak self] in
            defer { self?.legacyObservers[id] = nil }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    public func observeTransactions(
        _ onUpdate: @escaping @MainActor (StoreTransactionUpdate) async -> Void
    ) -> Task<Void, Never>? {
        let id = UUID()
        detailObservers[id] = onUpdate
        return Task { @MainActor [weak self] in
            defer { self?.detailObservers[id] = nil }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    public func presentOfferCodeRedemption() async throws {
        offerCodePresentationCount += 1
        if let offerCodeError {
            log?.info("store offer-code failed", category: "store")
            throw offerCodeError
        }
        log?.info("store offer-code presented", category: "store")
        guard let redeemedProductID else { return }
        if records[redeemedProductID] == nil {
            records[redeemedProductID] = Record(
                info: StoreProductInfo(id: redeemedProductID, displayName: redeemedProductID, displayPrice: ""),
                entitled: false,
                revoked: false,
                expired: false
            )
        }
        records[redeemedProductID]?.entitled = true
        records[redeemedProductID]?.revoked = false
        records[redeemedProductID]?.expired = false
        log?.info("store transaction update active true", category: "store")
        await notify(
            StoreTransactionUpdate(
                productID: redeemedProductID,
                transactionID: 1,
                revoked: false,
                expired: false
            )
        )
    }

    /// Delivers an entitlement the way `Transaction.updates` does, without a purchase call.
    /// Pass `revoked: true` or `expired: true` to drop it from current entitlements.
    public func deliverExternalEntitlement(
        productID: String,
        transactionID: UInt64 = 1,
        revoked: Bool = false,
        expired: Bool = false
    ) async {
        if records[productID] == nil {
            records[productID] = Record(
                info: StoreProductInfo(id: productID, displayName: productID, displayPrice: ""),
                entitled: false,
                revoked: false,
                expired: false
            )
        }
        records[productID]?.entitled = true
        records[productID]?.revoked = revoked
        records[productID]?.expired = expired
        let update = StoreTransactionUpdate(
            productID: productID,
            transactionID: transactionID,
            revoked: revoked,
            expired: expired
        )
        log?.info("store transaction update active \(update.isActive)", category: "store")
        await notify(update)
    }

    /// Reports an unverified transaction without adding it to current entitlements.
    public func deliverUnverified(
        productID: String,
        transactionID: UInt64? = nil,
        verificationError: VerificationResult<Transaction>.VerificationError = .invalidSignature
    ) {
        log?.error(
            StoreVerification.unverifiedMessage(productID: productID, error: verificationError),
            category: "store"
        )
        unverifiedHandler(
            UnverifiedTransactionEvent(
                productID: productID,
                transactionID: transactionID,
                verificationError: verificationError
            )
        )
    }

    private func apply(_ outcome: StorePurchaseOutcome, purchasedID: String) {
        guard case .purchased(let productID) = outcome else { return }
        let id = productID.isEmpty ? purchasedID : productID
        if records[id] == nil {
            records[id] = Record(
                info: StoreProductInfo(id: id, displayName: id, displayPrice: ""),
                entitled: true,
                revoked: false,
                expired: false
            )
        } else {
            records[id]?.entitled = true
            records[id]?.revoked = false
            records[id]?.expired = false
        }
    }

    private func logOutcome(_ outcome: StorePurchaseOutcome) {
        switch outcome {
        case .purchased:
            log?.info("store purchase purchased", category: "store")
        case .pending:
            log?.info("store purchase pending", category: "store")
        case .cancelled:
            log?.info("store purchase cancelled", category: "store")
        }
    }

    private func notify(_ update: StoreTransactionUpdate) async {
        for callback in legacyObservers.values {
            await callback()
        }
        for callback in detailObservers.values {
            await callback(update)
        }
    }
}
