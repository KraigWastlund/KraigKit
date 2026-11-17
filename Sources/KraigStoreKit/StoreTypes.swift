import Foundation

/// A product the store returned. The app supplies the product id when it asks.
/// Display name and price come from StoreKit, not from the kit.
public struct StoreProductInfo: Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let displayPrice: String

    public init(id: String, displayName: String, displayPrice: String) {
        self.id = id
        self.displayName = displayName
        self.displayPrice = displayPrice
    }
}

/// How a purchase finished. A redeemed offer code does not return here.
/// It arrives later through transaction updates and current entitlements.
public enum StorePurchaseOutcome: Equatable, Hashable, Sendable {
    case purchased(productID: String)
    case cancelled
    case pending
}

/// Failures the store reports. There is no code-entry or bypass case.
/// Free unlocks for friends go through Apple's offer-code sheet.
public enum StoreError: Error, Equatable, Hashable, Sendable {
    /// StoreKit could not verify the transaction signature.
    case failedVerification
    /// The product id is not in the loaded catalog and the store did not return it.
    case unknownProduct
    /// The store could not be reached. Purchases, product loads, and restore use this for offline.
    case unavailable
    /// Apple's offer-code sheet could not be presented on this platform or without a window scene.
    case offerCodeUnavailable
}
