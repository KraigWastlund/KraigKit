import KraigLogging
import KraigStoreKit
import StoreKit
import XCTest

/// Swift 5 call sites for the store. Product ids here are test fixtures, not an app catalog.
final class Swift5StoreKitTests: XCTestCase {
    func testFakeStoreFromSwift5() async throws {
        let log = Log(subsystem: "client.test", minimumLevel: .info)
        let backend = await FakeStoreBackend(log: log)
        let info = StoreProductInfo(id: "test.client.item", displayName: "Item", displayPrice: "$1.00")
        await backend.setProduct(info)

        let loaded = try await backend.products(for: [info.id])
        XCTAssertEqual(loaded.first?.displayPrice, "$1.00")

        let bought = try await backend.purchase(info.id)
        XCTAssertEqual(bought, .purchased(productID: info.id))
        var owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains(info.id))

        await backend.setPurchaseResult(.success(.pending), for: info.id)
        let pending = try await backend.purchase(info.id)
        XCTAssertEqual(pending, .pending)

        await backend.setPurchaseResult(.success(.cancelled), for: info.id)
        let cancelled = try await backend.purchase(info.id)
        XCTAssertEqual(cancelled, .cancelled)

        await backend.setOffline(true)
        do {
            _ = try await backend.purchase(info.id)
            XCTFail("expected offline")
        } catch let error as StoreError {
            XCTAssertEqual(error, .unavailable)
        }
        await backend.setOffline(false)

        await backend.setProduct(
            StoreProductInfo(id: "test.client.revoked", displayName: "Old", displayPrice: "$1"),
            entitled: true,
            revoked: true
        )
        owned = await backend.currentEntitlements()
        XCTAssertFalse(owned.contains("test.client.revoked"))

        let task = await backend.observeTransactions { (_: StoreTransactionUpdate) in }
        let legacy = await backend.observeTransactions { }
        legacy?.cancel()
        await backend.setUnverifiedHandler { _ in }
        await backend.deliverUnverified(productID: "test.client.unverified", transactionID: 3, verificationError: .revokedCertificate)
        await backend.deliverExternalEntitlement(productID: "test.client.external")
        owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains("test.client.external"))
        task?.cancel()

        let backendForCode = backend
        await MainActor.run {
            backendForCode.redeemedProductID = "test.client.gift"
        }
        try await backend.presentOfferCodeRedemption()
        owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains("test.client.gift"))
        try await backend.sync()
        owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains("test.client.gift"))

        let lines = log.recentEntries.map(\.message).joined(separator: " ")
        XCTAssertTrue(lines.contains("store purchase pending"))
        XCTAssertFalse(lines.contains("test.client.item"))
        XCTAssertEqual(StoreError.failedVerification, StoreError.failedVerification)
        XCTAssertEqual(StoreError.offerCodeUnavailable, .offerCodeUnavailable)
    }
}
