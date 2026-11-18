import Foundation
import StoreKit

/// A StoreKit transaction whose signature did not verify.
///
/// `transactionID` is present when StoreKit decoded the transaction and absent when the
/// fake store is asked to report a failure without one. The JWS and receipt are not included.
public struct UnverifiedTransactionEvent: Equatable, Sendable {
    public let productID: String
    public let transactionID: UInt64?
    public let verificationError: VerificationResult<Transaction>.VerificationError

    public init(
        productID: String,
        transactionID: UInt64?,
        verificationError: VerificationResult<Transaction>.VerificationError
    ) {
        self.productID = productID
        self.transactionID = transactionID
        self.verificationError = verificationError
    }
}

/// A verified transaction that arrived outside `purchase`.
///
/// `revoked` is a refund or revocation. `expired` is a subscription whose expiration date has passed.
public struct StoreTransactionUpdate: Equatable, Sendable {
    public let productID: String
    public let transactionID: UInt64
    public let revoked: Bool
    public let expired: Bool

    public init(productID: String, transactionID: UInt64, revoked: Bool, expired: Bool) {
        self.productID = productID
        self.transactionID = transactionID
        self.revoked = revoked
        self.expired = expired
    }

    public var isActive: Bool { !revoked && !expired }
}
