import KraigShare
import XCTest

final class Swift5ShareTests: XCTestCase {
    func testLinkAndRoutingFromSwift5() {
        let config = ShareLinkConfig(
            universalLinkHost: "links.example.com",
            appStoreID: "id555",
            providerToken: nil
        )
        let builder = ShareLinkBuilder(config: config)
        let universal = builder.universalLink(path: "/ride/2", destination: .tiktok)
        XCTAssertEqual(universal?.absoluteString, "https://links.example.com/ride/2?ct=share-tiktok")
        let fallback = builder.appStoreFallback(destination: .messages)
        XCTAssertEqual(fallback?.absoluteString, "https://apps.apple.com/app/id555?ct=share-messages&mt=8")
        let text = builder.textFallback(caption: "Hello", path: "/ride/2", destination: .whatsApp)
        XCTAssertEqual(text, "Hello — https://links.example.com/ride/2?ct=share-whatsapp")

        let route = ShareRouter.route(
            for: ShareRouter.destination(forActivityType: "net.whatsapp.WhatsApp.ShareExtension"),
            hasVerticalClip: false
        )
        XCTAssertEqual(route.destination, .whatsApp)
        XCTAssertEqual(route.format, .cardAndText)
        XCTAssertEqual(route.campaignToken, "share-whatsapp")
        let settings = ShareCampaign.exact("settings_share")
        XCTAssertEqual(builder.campaignToken(for: .messages, campaign: settings), "settings_share")
        XCTAssertTrue(builder.universalLink(path: "/settings", destination: .mail, campaign: settings)?.query?.contains("ct=settings_share") == true)
        XCTAssertTrue(builder.appStoreFallback(destination: .x, campaign: settings)?.query?.contains("ct=settings_share") == true)
        XCTAssertFalse(ShareActivityAvailability.offersInstagramStories(facebookAppID: nil, canOpenStories: true))
    }

    @MainActor
    func testPayloadFromSwift5() {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
        let file = ShareFile(
            fileURL: URL(fileURLWithPath: "/tmp/ride.gpx"),
            typeIdentifier: "com.topografix.gpx",
            fallbackTypeIdentifier: "public.xml"
        )
        let payload = SharePayload(
            title: "Sample",
            caption: "Caption",
            path: "/level/1",
            altText: "Sample image",
            cardImage: { png },
            file: file
        )
        XCTAssertTrue(ShareRouter.offersFile(for: .messages))
        XCTAssertFalse(ShareRouter.offersFile(for: .photos))
        let config = ShareLinkConfig(universalLinkHost: "links.example.com", appStoreID: "555")
        let item = ShareItemBuilder.build(payload: payload, config: config, destination: .mail)
        XCTAssertEqual(item.route.format, .cardAndText)
        XCTAssertEqual(item.text, "Caption — https://links.example.com/level/1?ct=share-mail")
        XCTAssertEqual(item.altText, "Sample image")
        let share = KraigShare(config: config)
        XCTAssertEqual(share.config.appStoreID, "555")
    }
}
