import KraigShare
import StoreKit
import SwiftUI
import XCTest
@testable import KraigMoreApps

@MainActor
final class MoreAppsTests: XCTestCase {
    func testBuiltInCatalog() {
        XCTAssertEqual(MoreAppsCatalog.builtIn.map(\.bundleIdentifier), [
            "com.ktw.spacey",
            "com.v2kapps.motometer",
            "com.ktw.boing",
        ])
        XCTAssertEqual(MoreAppsCatalog.lostInSpacey.appStoreID, "1061237934")
        XCTAssertEqual(MoreAppsCatalog.lostInSpacey.slug, "spacey")
        XCTAssertEqual(MoreAppsCatalog.lostInSpacey.tagline, "Swipe, slingshot, get home")
        XCTAssertNil(MoreAppsCatalog.lostInSpacey.universalLink)
        XCTAssertEqual(MoreAppsCatalog.rideSpeed.appStoreID, "1507079238")
        XCTAssertEqual(MoreAppsCatalog.rideSpeed.slug, "ridespeed")
        XCTAssertEqual(MoreAppsCatalog.boing.appStoreID, "6450435508")
        XCTAssertEqual(MoreAppsCatalog.boing.slug, "boing")
        XCTAssertEqual(MoreAppsLayout.horizontalPadding, 24)
        XCTAssertEqual(MoreAppsLayout.verticalPadding, 16)
        XCTAssertEqual(MoreAppsLayout.rowSpacing, 12)
        XCTAssertNil(MoreAppsStyle.system.tint)
        XCTAssertNil(MoreAppsStyle.system.rowBackground)
    }

    func testEntriesHideOverrideAndExtend() {
        var boing = MoreAppsCatalog.boing
        boing.tagline = "Custom"
        boing.universalLink = URL(string: "https://links.example.com/boing")
        boing.iconAssetName = "BoingIcon"
        let extra = MoreApp(
            name: "Stud Buddy",
            appStoreID: "111",
            bundleIdentifier: "com.ktw.stud",
            slug: "stud",
            tagline: "Extra"
        )
        let visible = MoreAppsCatalog.entries(
            overrides: [boing],
            additional: [extra],
            hiding: "com.ktw.spacey"
        )
        XCTAssertEqual(visible.map(\.bundleIdentifier), ["com.v2kapps.motometer", "com.ktw.boing", "com.ktw.stud"])
        XCTAssertEqual(visible[1].tagline, "Custom")
        XCTAssertEqual(visible[1].universalLink?.absoluteString, "https://links.example.com/boing")
        XCTAssertEqual(visible[1].iconAssetName, "BoingIcon")

        let replaced = MoreAppsCatalog.entries(
            overrides: [boing],
            additional: [MoreApp(
                name: "Boing Two",
                appStoreID: "6450435508",
                bundleIdentifier: "com.ktw.boing",
                slug: "boing",
                tagline: "Later"
            )],
            hiding: nil
        )
        XCTAssertEqual(replaced.filter { $0.bundleIdentifier == "com.ktw.boing" }.map(\.tagline), ["Later"])
        XCTAssertEqual(replaced.count, 3)
    }

    func testCampaignTokenUsesShareSanitizer() {
        XCTAssertEqual(MoreAppsCampaign.token(sourceSlug: "boing"), "boing-moreapps")
        XCTAssertEqual(MoreAppsCampaign.token(sourceSlug: "Boing!!"), "boing-moreapps")
        XCTAssertEqual(MoreAppsCampaign.token(sourceSlug: "!!!"), "app-moreapps")
        XCTAssertEqual(
            MoreAppsCampaign.token(sourceBundleIdentifier: "com.ktw.boing"),
            "boing-moreapps"
        )
        let custom = MoreApp(
            name: "Boing",
            appStoreID: "6450435508",
            bundleIdentifier: "com.ktw.boing",
            slug: "bounce",
            tagline: ""
        )
        XCTAssertEqual(
            MoreAppsCampaign.token(
                sourceBundleIdentifier: "com.ktw.boing",
                catalog: MoreAppsCatalog.builtIn + [custom]
            ),
            "bounce-moreapps"
        )
        XCTAssertEqual(
            MoreAppsCampaign.token(sourceBundleIdentifier: "com.example.rides", sourceSlug: "ridespeed"),
            "ridespeed-moreapps"
        )
        XCTAssertEqual(ShareCampaign.sanitize("boing-moreapps"), "boing-moreapps")
    }

    func testStoreRequestReusesShareLinkCampaignItems() {
        let request = MoreAppsStoreRequest.make(
            appStoreID: "id6450435508",
            campaignToken: MoreAppsCampaign.token(sourceSlug: "boing"),
            providerToken: " provider-token "
        )
        XCTAssertEqual(request?.appStoreID, "6450435508")
        XCTAssertEqual(request?.campaignToken, "boing-moreapps")
        XCTAssertEqual(request?.providerToken, "provider-token")
        XCTAssertEqual(
            request?.webURL.absoluteString,
            "https://apps.apple.com/app/id6450435508?pt=provider-token&ct=boing-moreapps&mt=8"
        )
        let plain = MoreAppsStoreRequest.make(appStoreID: "1507079238", campaignToken: "spacey-moreapps", providerToken: "  ")
        XCTAssertNil(plain?.providerToken)
        XCTAssertFalse(plain?.webURL.absoluteString.contains("pt=") ?? true)
        XCTAssertNil(MoreAppsStoreRequest.make(appStoreID: "not-a-number", campaignToken: "boing-moreapps", providerToken: nil))
        #if os(iOS)
        let parameters = request?.productParameters()
        XCTAssertEqual(parameters?[SKStoreProductParameterITunesItemIdentifier] as? String, "6450435508")
        XCTAssertEqual(parameters?[SKStoreProductParameterCampaignToken] as? String, "boing-moreapps")
        XCTAssertEqual(parameters?[SKStoreProductParameterProviderToken] as? String, "provider-token")
        XCTAssertNil(plain?.productParameters()[SKStoreProductParameterProviderToken])
        #endif
    }

    func testOpenUsesUniversalLinkThenStore() async {
        var boing = MoreAppsCatalog.boing
        boing.universalLink = URL(string: "https://links.example.com/boing")
        var opened: [URL] = []
        var presented: [MoreAppsStoreRequest] = []
        var web: [URL] = []
        await MoreAppsOpening.open(
            app: boing,
            campaignToken: "spacey-moreapps",
            providerToken: nil,
            openUniversalLink: { url in
                opened.append(url)
                return true
            },
            presentStore: { presented.append($0) },
            openWeb: { web.append($0) },
            prefersInAppStore: true
        )
        XCTAssertEqual(opened.map(\.absoluteString), ["https://links.example.com/boing"])
        XCTAssertTrue(presented.isEmpty)
        XCTAssertTrue(web.isEmpty)

        await MoreAppsOpening.open(
            app: boing,
            campaignToken: "spacey-moreapps",
            providerToken: "provider-token",
            openUniversalLink: { _ in false },
            presentStore: { presented.append($0) },
            openWeb: { web.append($0) },
            prefersInAppStore: true
        )
        XCTAssertEqual(presented.count, 1)
        XCTAssertEqual(presented[0].campaignToken, "spacey-moreapps")
        XCTAssertEqual(presented[0].providerToken, "provider-token")
        XCTAssertEqual(presented[0].appStoreID, "6450435508")

        presented.removeAll()
        await MoreAppsOpening.open(
            app: MoreAppsCatalog.rideSpeed,
            campaignToken: "boing-moreapps",
            providerToken: nil,
            openUniversalLink: { _ in
                XCTFail("no universal link")
                return true
            },
            presentStore: { presented.append($0) },
            openWeb: { web.append($0) },
            prefersInAppStore: false
        )
        XCTAssertTrue(presented.isEmpty)
        XCTAssertEqual(web.first?.absoluteString, "https://apps.apple.com/app/id1507079238?ct=boing-moreapps&mt=8")
    }

    func testOverlayPickSkipsTheCurrentApp() {
        let picked = MoreAppsSelection.pick(from: MoreAppsCatalog.builtIn, hiding: "com.ktw.boing") { index in
            XCTAssertEqual(index, 2)
            return 1
        }
        XCTAssertEqual(picked?.slug, "ridespeed")
        XCTAssertNil(MoreAppsSelection.pick(from: [MoreAppsCatalog.boing], hiding: "com.ktw.boing") { _ in 0 })
        let wrapped = MoreAppsSelection.pick(from: MoreAppsCatalog.builtIn, hiding: "com.ktw.spacey") { _ in -1 }
        XCTAssertEqual(wrapped?.slug, "boing")
    }

    func testLookupFixturePrefers512() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "lookup", withExtension: "json"))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(
            AppStoreArtworkLookup.artworkURL(from: data)?.absoluteString,
            "https://example.com/512.jpg"
        )
        XCTAssertEqual(
            AppStoreArtworkLookup.lookupURL(appStoreID: "id6450435508")?.absoluteString,
            "https://itunes.apple.com/lookup?id=6450435508"
        )
        XCTAssertNil(AppStoreArtworkLookup.lookupURL(appStoreID: "not-a-number"))
    }

    func testLookupFallsBackAndRejectsBadURLs() {
        let fallback = Data(#"{"resultCount":1,"results":[{"artworkUrl100":"https://example.com/100.jpg"}]}"#.utf8)
        XCTAssertEqual(AppStoreArtworkLookup.artworkURL(from: fallback)?.absoluteString, "https://example.com/100.jpg")
        let empty512 = Data(#"{"results":[{"artworkUrl512":"  ","artworkUrl100":"https://example.com/100.jpg"}]}"#.utf8)
        XCTAssertEqual(AppStoreArtworkLookup.artworkURL(from: empty512)?.absoluteString, "https://example.com/100.jpg")
        let insecure = Data(#"{"results":[{"artworkUrl512":"http://example.com/512.jpg","artworkUrl100":"https://example.com/100.jpg"}]}"#.utf8)
        XCTAssertEqual(AppStoreArtworkLookup.artworkURL(from: insecure)?.absoluteString, "https://example.com/100.jpg")
        XCTAssertNil(AppStoreArtworkLookup.artworkURL(from: Data(#"{"resultCount":0,"results":[]}"#.utf8)))
        XCTAssertNil(AppStoreArtworkLookup.artworkURL(from: Data("not json".utf8)))
        XCTAssertTrue(AppStoreArtworkLookup.looksLikeImage(Data([0xFF, 0xD8, 0xFF, 0xD9])))
        XCTAssertFalse(AppStoreArtworkLookup.looksLikeImage(Data("nope".utf8)))
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(AppStoreArtworkLookup.needsRefresh(fetchedAt: now.addingTimeInterval(-86_399), now: now))
        XCTAssertTrue(AppStoreArtworkLookup.needsRefresh(fetchedAt: now.addingTimeInterval(-86_400), now: now))
        XCTAssertTrue(AppStoreArtworkLookup.needsRefresh(fetchedAt: nil, now: now))
    }

    func testIconFallsBackToAMonogram() {
        XCTAssertEqual(MoreAppsIcons.monogram(for: "Lost in Spacey"), "L")
        XCTAssertEqual(MoreAppsIcons.monogram(for: "  "), "?")
        XCTAssertEqual(MoreAppsIcons.choice(for: MoreAppsCatalog.boing), .monogram("B"))
        XCTAssertEqual(MoreAppsIcons.choice(assetName: nil, monogram: "R"), .monogram("R"))
        XCTAssertEqual(MoreAppsIcons.choice(assetName: "  ", monogram: "R"), .monogram("R"))
        XCTAssertEqual(MoreAppsIcons.choice(assetName: "missing-icon-asset", monogram: "R"), .monogram("R"))
        var withImage = MoreAppsCatalog.rideSpeed
        withImage.icon = Image(systemName: "speedometer")
        withImage.iconAssetName = "missing-icon-asset"
        XCTAssertEqual(MoreAppsIcons.choice(for: withImage), .image)
        XCTAssertFalse(MoreAppsIcons.usesStoreIcon(withImage))
        XCTAssertTrue(MoreAppsIcons.usesStoreIcon(MoreAppsCatalog.boing))
        var named = MoreAppsCatalog.boing
        named.iconAssetName = "BoingIcon"
        XCTAssertFalse(MoreAppsIcons.usesStoreIcon(named))
        let symbol = MoreAppsIcons.choice(assetName: "app.fill", monogram: "A")
        XCTAssertEqual(symbol, .symbol("app.fill"))
        _ = MoreAppsView(
            sourceBundleIdentifier: "com.ktw.boing",
            sourceSlug: "boing",
            providerToken: "provider-token"
        )
        _ = MoreAppsLinkRow()
            .moreAppsStyle(MoreAppsStyle(tint: .accentColor, rowBackground: .clear))
            .moreAppsOverlay(isPresented: .constant(false), sourceBundleIdentifier: "com.ktw.boing", chooseIndex: { _ in 0 })
        XCTAssertEqual(MoreAppsAccessibility.rowIdentifier("com.ktw.boing"), "kraigkit.moreapps.row.com.ktw.boing")
    }
}
