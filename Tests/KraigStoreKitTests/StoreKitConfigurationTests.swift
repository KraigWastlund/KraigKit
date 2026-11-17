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
        session.disableDialogs = true
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()

        let transaction = try await session.buyProduct(identifier: productID)

        let backend = StoreKitBackend()
        var entitled = await backend.currentEntitlements()
        if !entitled.contains(productID) {
            try await Task.sleep(nanoseconds: 300_000_000)
            entitled = await backend.currentEntitlements()
        }
        XCTAssertTrue(entitled.contains(productID))

        try session.refundTransaction(identifier: UInt(transaction.id))
        var afterRefund = await backend.currentEntitlements()
        if afterRefund.contains(productID) {
            try await Task.sleep(nanoseconds: 300_000_000)
            afterRefund = await backend.currentEntitlements()
        }
        XCTAssertFalse(afterRefund.contains(productID))
    }
}
