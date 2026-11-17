import Foundation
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
