import Foundation
import KraigLogging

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
    }

    private var records: [String: Record] = [:]
    private var scripted: [String: Result<StorePurchaseOutcome, StoreError>] = [:]
    private var observers: [UUID: @MainActor () async -> Void] = [:]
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

    public init(log: Log? = nil) {
        self.log = log
    }

    /// Adds a catalog row. `entitled` and `revoked` describe ownership before any purchase.
    /// A revoked row is omitted from ``currentEntitlements()``.
    public func setProduct(
        _ info: StoreProductInfo,
        entitled: Bool = false,
        revoked: Bool = false
    ) {
        records[info.id] = Record(info: info, entitled: entitled, revoked: revoked)
    }

    /// The next ``purchase(_:)`` for this id returns or throws `result` instead of succeeding.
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
        if let scripted = scripted[id] {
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
            guard record.entitled, !record.revoked else { return nil }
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

    public func observeTransactions(_ onChange: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        let id = UUID()
        observers[id] = onChange
        return Task { @MainActor [weak self] in
            defer { self?.observers[id] = nil }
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
                revoked: false
            )
        }
        records[redeemedProductID]?.entitled = true
        records[redeemedProductID]?.revoked = false
        log?.info("store transaction update active true", category: "store")
        await notifyObservers()
    }

    /// Delivers an entitlement the way `Transaction.updates` does, without a purchase call.
    /// Pass `revoked: true` to simulate a refund that must disappear from current entitlements.
    public func deliverExternalEntitlement(productID: String, revoked: Bool = false) async {
        if records[productID] == nil {
            records[productID] = Record(
                info: StoreProductInfo(id: productID, displayName: productID, displayPrice: ""),
                entitled: false,
                revoked: false
            )
        }
        records[productID]?.entitled = true
        records[productID]?.revoked = revoked
        let active = !revoked
        log?.info("store transaction update active \(active)", category: "store")
        await notifyObservers()
    }

    private func apply(_ outcome: StorePurchaseOutcome, purchasedID: String) {
        guard case .purchased(let productID) = outcome else { return }
        let id = productID.isEmpty ? purchasedID : productID
        if records[id] == nil {
            records[id] = Record(
                info: StoreProductInfo(id: id, displayName: id, displayPrice: ""),
                entitled: true,
                revoked: false
            )
        } else {
            records[id]?.entitled = true
            records[id]?.revoked = false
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

    private func notifyObservers() async {
        let callbacks = Array(observers.values)
        for callback in callbacks {
            await callback()
        }
    }
}
