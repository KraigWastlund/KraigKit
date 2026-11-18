import Foundation
import KraigLogging
import StoreKit

enum StoreVerification {
    /// Reads a StoreKit 2 verification result. StoreKit checks the JWS signature.
    /// Unverified transactions are rejected.
    static func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }

    /// Revoked and refunded transactions stay out of the entitled set.
    static func isActiveEntitlement(revocationDate: Date?) -> Bool {
        revocationDate == nil
    }

    /// A subscription whose expiration date is in the past. Non-consumables have no expiration.
    static func isExpired(expirationDate: Date?, now: Date) -> Bool {
        guard let expirationDate else { return false }
        return expirationDate <= now
    }

    /// `StoreKitError.userCancelled` is the thrown form of the person dismissing payment.
    /// `Product.PurchaseError` has no cancellation case, so those errors stay failures.
    /// `Product.PurchaseResult.userCancelled` is handled separately and is not an error.
    static func isUserCancelled(_ error: Error) -> Bool {
        if let storeError = error as? StoreKitError, case .userCancelled = storeError {
            return true
        }
        return false
    }

    static func unverifiedMessage(
        productID: String,
        error: VerificationResult<Transaction>.VerificationError
    ) -> LogMessage {
        "store unverified product \(productID, privacy: .public) error \(String(describing: error), privacy: .public)"
    }

    static func isOffline(_ error: Error) -> Bool {
        if let storeError = error as? StoreKitError {
            if case .networkError = storeError {
                return true
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dataNotAllowed:
                return true
            default:
                return false
            }
        }
        return false
    }
}
