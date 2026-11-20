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
        XCTAssertEqual(MoreAppsCatalog.lostInSpacey.tagline, "Get home before the void takes you.")
        XCTAssertEqual(MoreAppsCatalog.rideSpeed.tagline, "Speedometer, map and altimeter built for motorcyclists.")
        XCTAssertEqual(MoreAppsCatalog.boing.tagline, "Bounce, break bricks and beat your best round.")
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
            presentation: .storeSheet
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
            presentation: .storeSheet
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
            presentation: .appStoreApp
        )
        XCTAssertTrue(presented.isEmpty)
        XCTAssertEqual(web.first?.absoluteString, "https://apps.apple.com/app/id1507079238?ct=boing-moreapps&mt=8")
    }

    func testDefaultPresentationOpensTheAppStoreApp() async {
        XCTAssertEqual(MoreAppsOpening.defaultPresentation, .appStoreApp)
        var presented: [MoreAppsStoreRequest] = []
        var web: [URL] = []
        await MoreAppsOpening.open(
            app: MoreAppsCatalog.rideSpeed,
            campaignToken: "boing-moreapps",
            providerToken: nil,
            openUniversalLink: { _ in false },
            presentStore: { presented.append($0) },
            openWeb: { web.append($0) }
        )
        XCTAssertTrue(presented.isEmpty)
        let storeURL = web.first?.absoluteString ?? ""
        XCTAssertTrue(storeURL.contains("https://apps.apple.com/app/id1507079238"))
        XCTAssertTrue(storeURL.contains("ct=boing-moreapps"))
    }

    func testLookupFixturePrefers512() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "lookup", withExtension: "json"))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(
            AppStoreArtworkLookup.artworkURL(from: data)?.absoluteString,
            "https://example.com/512.jpg"
        )
        let record = try XCTUnwrap(AppStoreArtworkLookup.record(from: data))
        XCTAssertTrue(record.found)
        XCTAssertEqual(record.trackName, "Boing")
        XCTAssertEqual(record.tagline, "Bouncy levels with a friend.")
        XCTAssertEqual(record.averageUserRating ?? 0, 4.8, accuracy: 0.01)
        XCTAssertEqual(record.userRatingCount, 12)
        XCTAssertEqual(record.primaryGenreId, 6014)
        XCTAssertEqual(record.primaryGenreName, "Games")
        let games = MoreAppsCopy.genreName(id: 6014)
        XCTAssertEqual(
            MoreAppsDisplay.genreCaption(id: record.primaryGenreId, fallbackName: record.primaryGenreName, rating: record.averageUserRating, ratingCount: record.userRatingCount),
            "\(games ?? "") · ★ 4.8"
        )
        let lookup = AppStoreArtworkLookup.lookupURL(appStoreID: "id6450435508", country: "us", language: "en_us")
        XCTAssertEqual(lookup?.absoluteString, "https://itunes.apple.com/lookup?id=6450435508&country=us&lang=en_us")
        XCTAssertTrue(lookup?.query?.contains("country=us") == true)
        XCTAssertTrue(lookup?.query?.contains("lang=en_us") == true)
        XCTAssertNil(AppStoreArtworkLookup.lookupURL(appStoreID: "not-a-number", country: "us", language: "en_us"))
        XCTAssertEqual(AppStoreArtworkLookup.cacheKey(appStoreID: "6450435508", country: "US", language: "EN-US"), "6450435508-us-en_us")
        XCTAssertNotEqual(
            AppStoreArtworkLookup.cacheKey(appStoreID: "6450435508", country: "us", language: "en_us"),
            AppStoreArtworkLookup.cacheKey(appStoreID: "6450435508", country: "gb", language: "en_gb")
        )
        let french = Locale(identifier: "fr_CA")
        XCTAssertEqual(AppStoreArtworkLookup.countryCode(nil, locale: french), "ca")
        XCTAssertEqual(AppStoreArtworkLookup.languageCode(nil, locale: french), "fr_ca")
        XCTAssertEqual(MoreAppsLookupLocale(country: "GB", language: "en-GB").country, "gb")
        XCTAssertEqual(MoreAppsLookupLocale(country: "GB", language: "en-GB").language, "en_gb")
    }

    func testLookupFallsBackAndRejectsBadURLs() throws {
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
        let empty = Data(#"{"resultCount":0,"results":[]}"#.utf8)
        let missing = try XCTUnwrap(AppStoreArtworkLookup.record(from: empty))
        XCTAssertFalse(missing.found)
        XCTAssertNil(missing.trackName)
        XCTAssertNil(AppStoreArtworkLookup.artworkURL(from: empty))
    }

    func testTaglineTrimsTheFirstSentence() {
        XCTAssertEqual(
            AppStoreArtworkLookup.tagline(from: "Get home before the void takes you. Oxygen is ticking."),
            "Get home before the void takes you."
        )
        XCTAssertEqual(AppStoreArtworkLookup.tagline(from: "First line\nSecond line stays hidden."), "First line")
        XCTAssertEqual(AppStoreArtworkLookup.tagline(from: "   "), "")
        let word = "word "
        let long = String(repeating: word, count: 30)
        let clipped = AppStoreArtworkLookup.tagline(from: long, limit: 90)
        XCTAssertTrue(clipped.hasSuffix("…"))
        XCTAssertFalse(clipped.dropLast().contains("…"))
        XCTAssertLessThanOrEqual(clipped.count, 91)
        XCTAssertFalse(clipped.dropLast().hasSuffix(" "))
    }

    func testFieldPrecedence() {
        XCTAssertEqual(MoreAppsDisplay.preferred("Custom", live: "Live", bundled: "Bundled"), "Custom")
        XCTAssertEqual(MoreAppsDisplay.preferred(nil, live: "Live", bundled: "Bundled"), "Live")
        XCTAssertEqual(MoreAppsDisplay.preferred("  ", live: "Live", bundled: "Bundled"), "Live")
        XCTAssertEqual(MoreAppsDisplay.preferred(nil, live: " ", bundled: "Bundled"), "Bundled")
        XCTAssertEqual(MoreAppsDisplay.actionTitle(universalLink: nil, canOpen: { _ in true }), "View")
        let link = URL(string: "https://links.example.com/boing")
        XCTAssertEqual(MoreAppsDisplay.actionTitle(universalLink: link, canOpen: { _ in true }), "Open")
        XCTAssertEqual(MoreAppsDisplay.actionTitle(universalLink: link, canOpen: { _ in false }), "View")

        var boing = MoreAppsCatalog.boing
        boing.name = "Boing!"
        let rows = MoreAppsCatalog.listed(overrides: [boing], hiding: nil)
        let row = rows.first { $0.app.bundleIdentifier == "com.ktw.boing" }
        XCTAssertEqual(row?.hostOverrodeName, true)
        XCTAssertEqual(row?.hostOverrodeTagline, false)
        XCTAssertEqual(row?.hostSuppliedIcon, false)
        XCTAssertEqual(
            MoreAppsDisplay.preferred(row?.hostOverrodeName == true ? row?.app.name : nil, live: "Live Boing", bundled: MoreAppsCatalog.boing.name),
            "Boing!"
        )
        XCTAssertEqual(
            MoreAppsDisplay.preferred(row?.hostOverrodeTagline == true ? row?.app.tagline : nil, live: "Live tagline", bundled: MoreAppsCatalog.boing.tagline),
            "Live tagline"
        )
        let plain = MoreAppsCatalog.listed(hiding: "com.ktw.boing")
        XCTAssertTrue(plain.allSatisfy { !$0.hostOverrodeName && !$0.hostOverrodeTagline })
    }

    func testZeroResultLookupIsCachedForADay() async {
        let clock = MoreAppsTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let log = MoreAppsFetchLog(lookup: Data(#"{"resultCount":0,"results":[]}"#.utf8))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MoreApps-\(UUID().uuidString)", isDirectory: true)
        let loader = MoreAppsMetadataLoader(directory: directory, now: { clock.date }, fetch: { url in
            await log.record(url)
        })
        let first = await loader.load(appStoreID: "6450435508")
        XCTAssertEqual(first?.metadata.found, false)
        XCTAssertNil(first?.image)
        let countAfterFirst = await log.count()
        XCTAssertEqual(countAfterFirst, 1)
        let second = await loader.metadata(for: "6450435508")
        XCTAssertEqual(second?.found, false)
        let cachedImage = await loader.imageData(for: "id6450435508")
        XCTAssertNil(cachedImage)
        let countAfterSecond = await log.count()
        XCTAssertEqual(countAfterSecond, 1)
        clock.date = clock.date.addingTimeInterval(86_400)
        _ = await loader.load(appStoreID: "6450435508")
        let countAfterRefresh = await log.count()
        XCTAssertEqual(countAfterRefresh, 2)
        try? FileManager.default.removeItem(at: directory)
    }

    func testLocaleChangeUsesADifferentCacheKey() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MoreApps-locale-\(UUID().uuidString)", isDirectory: true)
        let log = MoreAppsFetchLog(lookup: Data(#"{"resultCount":0,"results":[]}"#.utf8))
        let loader = MoreAppsMetadataLoader(directory: directory, fetch: { url in
            await log.record(url)
        })
        let unitedStates = MoreAppsLookupLocale(country: "us", language: "en_us")
        let britain = MoreAppsLookupLocale(country: "gb", language: "en_gb")
        _ = await loader.load(appStoreID: "1507079238", locale: unitedStates)
        let afterUnitedStates = await log.count()
        XCTAssertEqual(afterUnitedStates, 1)
        _ = await loader.load(appStoreID: "1507079238", locale: unitedStates)
        let afterRepeat = await log.count()
        XCTAssertEqual(afterRepeat, 1)
        _ = await loader.load(appStoreID: "1507079238", locale: britain)
        let afterBritain = await log.count()
        XCTAssertEqual(afterBritain, 2)
        try? FileManager.default.removeItem(at: directory)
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
            .moreAppsStyle(MoreAppsStyle(tint: .accentColor, rowBackground: .clear, openTitle: "Open now", viewTitle: "See"))
        XCTAssertEqual(MoreAppsAccessibility.rowIdentifier("com.ktw.boing"), "kraigkit.moreapps.row.com.ktw.boing")
        XCTAssertEqual(MoreAppsLayout.iconSize, 60)
        XCTAssertEqual(MoreAppsLayout.iconCornerRadius(for: 60), 60 * 0.2237, accuracy: 0.001)
        XCTAssertEqual(MoreAppsLayout.horizontalPadding, 24)
        XCTAssertEqual(MoreAppsLayout.verticalPadding, 16)
        XCTAssertEqual(MoreAppsLayout.rowSpacing, 12)
    }

    func testGenreMappingAndMissingRating() {
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6014), MoreAppsCopy.text("Games", fallbackKey: "Games", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6010), MoreAppsCopy.text("Navigation", fallbackKey: "Navigation", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6003), MoreAppsCopy.text("Travel", fallbackKey: "Travel", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6004), MoreAppsCopy.text("Sports", fallbackKey: "Sports", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6016), MoreAppsCopy.text("Entertainment", fallbackKey: "Entertainment", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6002), MoreAppsCopy.text("Utilities", fallbackKey: "Utilities", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6012), MoreAppsCopy.text("Lifestyle", fallbackKey: "Lifestyle", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6013), MoreAppsCopy.text("Health & Fitness", fallbackKey: "Health & Fitness", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6011), MoreAppsCopy.text("Music", fallbackKey: "Music", comment: "App Store genre."))
        XCTAssertEqual(MoreAppsCopy.genreName(id: 6007), MoreAppsCopy.text("Productivity", fallbackKey: "Productivity", comment: "App Store genre."))
        XCTAssertNil(MoreAppsCopy.genreName(id: 9999))
        XCTAssertEqual(
            MoreAppsDisplay.genreCaption(id: 9999, fallbackName: "Education", rating: 4.2, ratingCount: 3),
            "Education · ★ 4.2"
        )
        XCTAssertEqual(MoreAppsDisplay.genreCaption(id: nil, fallbackName: "  ", rating: nil, ratingCount: nil), nil)
        XCTAssertEqual(MoreAppsCopy.resolved(fromApp: "Spiele", key: "Games", fromModule: "Games"), "Spiele")
        XCTAssertEqual(MoreAppsCopy.resolved(fromApp: "Games", key: "Games", fromModule: "Games"), "Games")
        XCTAssertEqual(MoreAppsDisplay.caption(genre: "Games", rating: 4.8, ratingCount: nil), "Games")
        XCTAssertEqual(MoreAppsDisplay.caption(genre: "Games", rating: nil, ratingCount: 12), "Games")
        XCTAssertEqual(MoreAppsDisplay.caption(genre: "Games", rating: 4.8, ratingCount: 0), "Games")
        XCTAssertFalse(MoreAppsDisplay.caption(genre: "Games", rating: nil, ratingCount: nil)?.contains("·") == true)
        XCTAssertEqual(MoreAppsDisplay.caption(genre: nil, rating: 4.8, ratingCount: 12), "★ 4.8")
        XCTAssertNil(MoreAppsDisplay.caption(genre: nil, rating: 4.8, ratingCount: nil))
        XCTAssertNil(MoreAppsDisplay.caption(genre: " ", rating: nil, ratingCount: nil))
    }
}

final class MoreAppsTestClock: @unchecked Sendable {
    var date: Date
    init(_ date: Date) { self.date = date }
}

actor MoreAppsFetchLog {
    private var calls = 0
    private let lookup: Data

    init(lookup: Data) {
        self.lookup = lookup
    }

    func record(_ url: URL) -> Data? {
        calls += 1
        if url.host == "itunes.apple.com" { return lookup }
        return nil
    }

    func count() -> Int { calls }
}
