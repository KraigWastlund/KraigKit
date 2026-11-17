import StoreKit
import StoreKitTest
import XCTest
@testable import KraigStoreKit

/// Loads the local StoreKit configuration and buys its non-consumable.
/// A redeemed offer code finishes in the same place: verified `Transaction.currentEntitlements`.
/// The product id exists only in this fixture. Apps keep their own ids.
@MainActor
final class StoreKitConfigurationTests: XCTestCase {
    private let productID = "test.kraigkit.unlock"

    func testConfigurationFileDescribesTheFixtureProduct() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "KraigKitTest", withExtension: "storekit"))
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let products = try XCTUnwrap(json["products"] as? [[String: Any]])
        let ids = products.compactMap { $0["productID"] as? String }
        XCTAssertEqual(ids, [productID])
        XCTAssertEqual(products.first?["type"] as? String, "NonConsumable")
        let settings = try XCTUnwrap(json["settings"] as? [String: Any])
        let errors = try XCTUnwrap(settings["_storeKitErrors"] as? [[String: Any]])
        let offerSheet = errors.first { $0["name"] as? String == "Offer Code Redeem Sheet" }
        XCTAssertEqual(offerSheet?["enabled"] as? Bool, false)
    }

    func testStoreKitConfigurationSimulatesARedeemedEntitlement() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "KraigKitTest", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()

        // Buy through StoreKit 2. `SKTestSession.buyProduct` is an off-device purchase,
        // and Xcode 26 throws when that path does not return a transaction JWS.
        let backend = StoreKitBackend()
        let loaded = try await backend.products(for: [productID])
        XCTAssertEqual(loaded.map(\.id), [productID])
        let bought = try await backend.purchase(productID)
        XCTAssertEqual(bought, .purchased(productID: productID))

        let entitled = await waitUntil(entitled: true, backend: backend)
        XCTAssertTrue(entitled.contains(productID))

        let latest = try XCTUnwrap(await Transaction.latest(for: productID))
        let transaction = try StoreVerification.verified(latest)
        try session.refundTransaction(identifier: UInt(transaction.id))

        let afterRefund = await waitUntil(entitled: false, backend: backend)
        XCTAssertFalse(afterRefund.contains(productID))
    }

    private func waitUntil(entitled: Bool, backend: StoreKitBackend) async -> Set<String> {
        let deadline = Date().addingTimeInterval(2)
        var ids = await backend.currentEntitlements()
        while Date() < deadline, ids.contains(productID) != entitled {
            try? await Task.sleep(nanoseconds: 100_000_000)
            ids = await backend.currentEntitlements()
        }
        return ids
    }
}
