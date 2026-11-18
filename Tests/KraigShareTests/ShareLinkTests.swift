import XCTest
@testable import KraigShare

final class ShareLinkTests: XCTestCase {
    private func config(token: String? = "provider-token") -> ShareLinkConfig {
        ShareLinkConfig(
            universalLinkHost: "links.example.com",
            appStoreID: "1234567890",
            providerToken: token
        )
    }

    func testUniversalLinkCarriesPathAndCampaignTokens() {
        let builder = ShareLinkBuilder(config: config())
        let url = builder.universalLink(path: "/level/3", destination: .tiktok)
        XCTAssertEqual(url?.absoluteString, "https://links.example.com/level/3?pt=provider-token&ct=share-tiktok")
        XCTAssertEqual(builder.campaignToken(for: .tiktok), "share-tiktok")
    }

    func testExistingQueryIsKeptAndHostFromAFullURLIsReplaced() {
        let builder = ShareLinkBuilder(config: config())
        let withQuery = builder.universalLink(path: "level/3?code=abc&pt=nope", destination: .messages)
        XCTAssertEqual(
            withQuery?.absoluteString,
            "https://links.example.com/level/3?code=abc&pt=provider-token&ct=share-messages"
        )
        let rewritten = builder.universalLink(path: "https://evil.example/ride/9?day=1", destination: .mail)
        XCTAssertEqual(
            rewritten?.absoluteString,
            "https://links.example.com/ride/9?day=1&pt=provider-token&ct=share-mail"
        )
    }

    func testMissingProviderTokenOmitsPt() {
        let builder = ShareLinkBuilder(config: config(token: "  "))
        let url = builder.universalLink(path: "/level/3", destination: .x)
        XCTAssertEqual(url?.absoluteString, "https://links.example.com/level/3?ct=share-x")
        XCTAssertFalse(url?.absoluteString.contains("pt=") ?? true)
    }

    func testAppStoreFallbackAndInvalidID() {
        let builder = ShareLinkBuilder(config: config())
        let fallback = builder.appStoreFallback(destination: .messages)
        XCTAssertEqual(
            fallback?.absoluteString,
            "https://apps.apple.com/app/id1234567890?pt=provider-token&ct=share-messages&mt=8"
        )
        let prefixed = ShareLinkConfig(universalLinkHost: "", appStoreID: "id42", providerToken: nil)
        let fromPrefix = ShareLinkBuilder(config: prefixed).appStoreFallback(destination: .other)
        XCTAssertEqual(fromPrefix?.absoluteString, "https://apps.apple.com/app/id42?ct=share-other&mt=8")

        let broken = ShareLinkConfig(universalLinkHost: "links.example.com", appStoreID: "not-a-number")
        XCTAssertNil(ShareLinkBuilder(config: broken).appStoreFallback(destination: .mail))
    }

    func testMissingHostFallsBackToTheAppStore() {
        let builder = ShareLinkBuilder(config: ShareLinkConfig(universalLinkHost: "user:pass@links.example.com", appStoreID: "99"))
        XCTAssertNil(builder.universalLink(path: "/a", destination: .whatsApp))
        let shared = builder.sharedURL(path: "/a", destination: .whatsApp)
        XCTAssertEqual(shared?.host, "apps.apple.com")
        XCTAssertTrue(shared?.absoluteString.contains("ct=share-whatsapp") ?? false)
    }

    func testExactCampaignIsUsedOnTheUniversalLinkAndTheAppStore() {
        let builder = ShareLinkBuilder(config: config())
        let campaign = ShareCampaign.exact("settings_share")
        let universal = builder.universalLink(path: "/settings", destination: .messages, campaign: campaign)
        let store = builder.appStoreFallback(destination: .mail, campaign: campaign)
        XCTAssertEqual(universal?.absoluteString, "https://links.example.com/settings?pt=provider-token&ct=settings_share")
        XCTAssertEqual(
            store?.absoluteString,
            "https://apps.apple.com/app/id1234567890?pt=provider-token&ct=settings_share&mt=8"
        )
        XCTAssertEqual(builder.campaignToken(for: .tiktok, campaign: campaign), "settings_share")
        XCTAssertEqual(
            builder.textFallback(caption: "Boing", path: "/settings", destination: .x, campaign: campaign),
            "Boing — https://links.example.com/settings?pt=provider-token&ct=settings_share"
        )
    }

    func testCampaignPrefixAndSanitizing() {
        XCTAssertEqual(ShareCampaign.perDestination(prefix: "promo").token(for: .tiktok), "promo-tiktok")
        XCTAssertEqual(
            ShareCampaign.perDestination(prefix: "promo").token(for: .instagramStories),
            "promo-instagram-stories"
        )
        XCTAssertEqual(ShareCampaign.perDestination().token(for: .messages), "share-messages")
        XCTAssertEqual(ShareCampaign.exact("settings share!").token(for: .mail), "settingsshare")
        XCTAssertEqual(ShareCampaign.exact("@@@").token(for: .mail), "share-mail")
        XCTAssertEqual(
            ShareCampaign.exact(String(repeating: "a", count: 50)).token(for: .mail),
            String(repeating: "a", count: 40)
        )
        let long = ShareCampaign.perDestination(prefix: String(repeating: "b", count: 50)).token(for: .instagramStories)
        XCTAssertEqual(long, String(repeating: "b", count: 21) + "-instagram-stories")
        XCTAssertEqual(long.count, 40)
    }

    func testTextFallbackUsesCaptionAndLink() {
        let builder = ShareLinkBuilder(config: config(token: nil))
        let line = builder.textFallback(caption: "Won the level", path: "/level/3", destination: .x)
        XCTAssertEqual(line, "Won the level — https://links.example.com/level/3?ct=share-x")
        XCTAssertEqual(builder.textFallback(caption: "  ", path: "/level/3", destination: .mail), "https://links.example.com/level/3?ct=share-mail")
    }

    func testSchemeAndHostAreConstrained() {
        XCTAssertEqual(ShareLinkBuilder.sanitizedScheme("javascript"), "https")
        XCTAssertEqual(ShareLinkBuilder.sanitizedHost("HTTPS://Links.Example.com/ignored"), "links.example.com")
        XCTAssertNil(ShareLinkBuilder.sanitizedHost("name@links.example.com"))
        XCTAssertNil(ShareLinkBuilder.numericAppStoreID("abc"))
        XCTAssertEqual(ShareLinkBuilder.numericAppStoreID("id007"), "007")
    }
}
