import KraigLogging
import StoreKit
import XCTest
@testable import KraigStoreKit

@MainActor
final class FakeStoreBackendTests: XCTestCase {
    func testPurchasePendingCancelledFailedAndOffline() async throws {
        let log = Log(subsystem: "test.store", minimumLevel: .info)
        let backend = FakeStoreBackend(log: log)
        let id = "test.kraigkit.item"
        backend.setProduct(StoreProductInfo(id: id, displayName: "Item", displayPrice: "$0.99"))

        let loaded = try await backend.products(for: [id, "missing"])
        XCTAssertEqual(loaded.map(\.id), [id])

        let bought = try await backend.purchase(id)
        XCTAssertEqual(bought, .purchased(productID: id))
        let owned = await backend.currentEntitlements()
        XCTAssertEqual(owned, [id])

        backend.setPurchaseResult(.success(.pending), for: id)
        let pending = try await backend.purchase(id)
        XCTAssertEqual(pending, .pending)

        backend.setPurchaseResult(.success(.cancelled), for: id)
        let cancelled = try await backend.purchase(id)
        XCTAssertEqual(cancelled, .cancelled)

        backend.setPurchaseResult(.failure(.failedVerification), for: id)
        do {
            _ = try await backend.purchase(id)
            XCTFail("expected verification failure")
        } catch let error as StoreError {
            XCTAssertEqual(error, .failedVerification)
        }

        backend.setOffline(true)
        do {
            _ = try await backend.products(for: [id])
            XCTFail("expected offline products")
        } catch let error as StoreError {
            XCTAssertEqual(error, .unavailable)
        }
        do {
            _ = try await backend.purchase(id)
            XCTFail("expected offline purchase")
        } catch let error as StoreError {
            XCTAssertEqual(error, .unavailable)
        }

        let lines = log.recentEntries.map(\.message).joined(separator: "\n")
        XCTAssertTrue(lines.contains("store purchase pending"))
        XCTAssertTrue(lines.contains("store purchase cancelled"))
        XCTAssertTrue(lines.contains("store purchase offline"))
        XCTAssertTrue(lines.contains("store products offline"))
        XCTAssertFalse(lines.contains("@"))
        XCTAssertFalse(lines.contains(id))
    }

    func testUnknownProductAndRevokedEntitlementAreExcluded() async throws {
        let backend = FakeStoreBackend()
        do {
            _ = try await backend.purchase("test.kraigkit.missing")
            XCTFail("expected unknown product")
        } catch let error as StoreError {
            XCTAssertEqual(error, .unknownProduct)
        }

        backend.setProduct(
            StoreProductInfo(id: "test.kraigkit.revoked", displayName: "Revoked", displayPrice: "$1"),
            entitled: true,
            revoked: true
        )
        let owned = await backend.currentEntitlements()
        XCTAssertFalse(owned.contains("test.kraigkit.revoked"))

        await backend.deliverExternalEntitlement(productID: "test.kraigkit.revoked", revoked: false)
        let restored = await backend.currentEntitlements()
        XCTAssertTrue(restored.contains("test.kraigkit.revoked"))

        await backend.deliverExternalEntitlement(productID: "test.kraigkit.revoked", revoked: true)
        let afterRefund = await backend.currentEntitlements()
        XCTAssertFalse(afterRefund.contains("test.kraigkit.revoked"))
    }

    func testOfferCodeFlowsThroughUpdatesAndRestore() async throws {
        let backend = FakeStoreBackend()
        let granted = ExpectationBox()
        let task = backend.observeTransactions {
            await granted.mark()
        }
        defer { task?.cancel() }

        backend.redeemedProductID = "test.kraigkit.gift"
        try await backend.presentOfferCodeRedemption()
        XCTAssertEqual(backend.offerCodePresentationCount, 1)

        let owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains("test.kraigkit.gift"))
        let sawUpdate = await granted.value
        XCTAssertTrue(sawUpdate)

        try await backend.sync()
        XCTAssertEqual(backend.syncCount, 1)
        let restored = await backend.currentEntitlements()
        XCTAssertTrue(restored.contains("test.kraigkit.gift"))

        backend.syncError = .unavailable
        do {
            try await backend.sync()
            XCTFail("expected restore failure")
        } catch let error as StoreError {
            XCTAssertEqual(error, .unavailable)
        }
        let stillOwned = await backend.currentEntitlements()
        XCTAssertTrue(stillOwned.contains("test.kraigkit.gift"))
    }

    func testDismissedOfferSheetDoesNotGrantAndHasNoCodeArgument() async throws {
        let backend = FakeStoreBackend()
        try await backend.presentOfferCodeRedemption()
        XCTAssertEqual(backend.offerCodePresentationCount, 1)
        let owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.isEmpty)

        backend.offerCodeError = .offerCodeUnavailable
        do {
            try await backend.presentOfferCodeRedemption()
            XCTFail("expected offer sheet failure")
        } catch let error as StoreError {
            XCTAssertEqual(error, .offerCodeUnavailable)
        }
    }

    func testScriptedPurchaseAppliesOnlyToTheNextPurchase() async throws {
        let backend = FakeStoreBackend()
        let id = "test.kraigkit.once"
        backend.setProduct(StoreProductInfo(id: id, displayName: "Once", displayPrice: "$1"))
        backend.setPurchaseResult(.success(.pending), for: id)

        let first = try await backend.purchase(id)
        XCTAssertEqual(first, .pending)
        let ownedWhilePending = await backend.currentEntitlements()
        XCTAssertFalse(ownedWhilePending.contains(id))

        let second = try await backend.purchase(id)
        XCTAssertEqual(second, .purchased(productID: id))
        let owned = await backend.currentEntitlements()
        XCTAssertTrue(owned.contains(id))
    }

    func testUnverifiedEventIsLoggedAndKeptOutOfEntitlements() async {
        let log = Log(subsystem: "test.store", minimumLevel: .info)
        let backend = FakeStoreBackend(log: log)
        let box = UnverifiedBox()
        backend.setUnverifiedHandler { event in
            box.store(event)
        }
        let id = "test.kraigkit.unverified"
        backend.setProduct(StoreProductInfo(id: id, displayName: "Bad", displayPrice: "$1"))

        backend.deliverUnverified(productID: id, transactionID: 42, verificationError: .invalidSignature)

        let event = box.event
        XCTAssertEqual(event?.productID, id)
        XCTAssertEqual(event?.transactionID, 42)
        XCTAssertEqual(event?.verificationError, .invalidSignature)
        let owned = await backend.currentEntitlements()
        XCTAssertFalse(owned.contains(id))
        let line = log.recentEntries.map(\.message).joined(separator: "\n")
        XCTAssertTrue(line.contains("store unverified product \(id) error invalidSignature"))
        XCTAssertFalse(line.contains("eyJ"))
        XCTAssertFalse(line.lowercased().contains("jws"))
    }

    func testTransactionUpdateCarriesRevocationAndExpiry() async {
        let backend = FakeStoreBackend()
        let box = UpdateBox()
        let task = backend.observeTransactions { update in
            await box.store(update)
        }
        defer { task?.cancel() }

        await backend.deliverExternalEntitlement(
            productID: "test.kraigkit.sub",
            transactionID: 7,
            revoked: true,
            expired: true
        )
        let update = await box.update
        XCTAssertEqual(update?.productID, "test.kraigkit.sub")
        XCTAssertEqual(update?.transactionID, 7)
        XCTAssertEqual(update?.revoked, true)
        XCTAssertEqual(update?.expired, true)
        let owned = await backend.currentEntitlements()
        XCTAssertFalse(owned.contains("test.kraigkit.sub"))
    }

    func testThrownUserCancellationMapsToCancelled() {
        XCTAssertTrue(StoreVerification.isUserCancelled(StoreKitError.userCancelled))
        XCTAssertFalse(StoreVerification.isUserCancelled(StoreError.failedVerification))
        XCTAssertFalse(StoreVerification.isUserCancelled(URLError(.cancelled)))
        XCTAssertFalse(StoreVerification.isExpired(expirationDate: nil, now: Date()))
        XCTAssertTrue(
            StoreVerification.isExpired(
                expirationDate: Date(timeIntervalSince1970: 10),
                now: Date(timeIntervalSince1970: 11)
            )
        )
    }

    func testActiveEntitlementIgnoresRevocationDate() {
        XCTAssertTrue(StoreVerification.isActiveEntitlement(revocationDate: nil))
        XCTAssertFalse(StoreVerification.isActiveEntitlement(revocationDate: Date(timeIntervalSince1970: 10)))
        XCTAssertTrue(StoreVerification.isOffline(URLError(.notConnectedToInternet)))
        XCTAssertFalse(StoreVerification.isOffline(StoreError.unknownProduct))
    }
}

private final class UnverifiedBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: UnverifiedTransactionEvent?

    func store(_ event: UnverifiedTransactionEvent) {
        lock.lock()
        stored = event
        lock.unlock()
    }

    var event: UnverifiedTransactionEvent? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

private actor UpdateBox {
    var update: StoreTransactionUpdate?

    func store(_ update: StoreTransactionUpdate) {
        self.update = update
    }
}

private actor ExpectationBox {
    private var flagged = false

    func mark() {
        flagged = true
    }

    var value: Bool { flagged }
}
