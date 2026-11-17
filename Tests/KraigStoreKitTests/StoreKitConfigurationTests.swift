import StoreKitTest
import XCTest
@testable import KraigStoreKit

/// Loads the local StoreKit configuration. The product id exists only in this fixture.
/// Apps keep their own ids.
///
/// A redeemed offer code is simulated on the fake backend. The Xcode 26 package test host
/// cannot finish a live purchase: the off-device buy returns no transaction JWS, and an
/// in-app purchase waits for a window this process does not have.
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

        let backend = FakeStoreBackend()
        backend.setProduct(
            StoreProductInfo(id: productID, displayName: "Test Unlock", displayPrice: "0.99")
        )
        let before = await backend.currentEntitlements()
        XCTAssertFalse(before.contains(productID))

        backend.redeemedProductID = productID
        try await backend.presentOfferCodeRedemption()
        let entitled = await backend.currentEntitlements()
        XCTAssertTrue(entitled.contains(productID))

        await backend.deliverExternalEntitlement(productID: productID, revoked: true)
        let afterRefund = await backend.currentEntitlements()
        XCTAssertFalse(afterRefund.contains(productID))
    }
}
