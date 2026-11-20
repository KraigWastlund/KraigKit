import KraigFeedback
import KraigMoreApps
import SwiftUI
import XCTest

@MainActor
final class Swift5MoreAppsTests: XCTestCase {
    func testMoreAppsFromSwift5() {
        XCTAssertEqual(MoreAppsCatalog.builtIn.count, 3)
        XCTAssertEqual(MoreAppsCampaign.token(sourceSlug: "boing"), "boing-moreapps")
        XCTAssertEqual(MoreAppsCatalog.boing.tagline, "Bounce, break bricks and beat your best round.")
        let presentation = MoreAppsPresentation.appStoreApp
        XCTAssertEqual(presentation, .appStoreApp)
        let hidden = MoreAppsCatalog.entries(hiding: "com.ktw.boing")
        XCTAssertFalse(hidden.contains { $0.bundleIdentifier == "com.ktw.boing" })
        XCTAssertEqual(hidden.count, 2)
        var style = MoreAppsStyle(tint: Color.accentColor, rowBackground: Color.clear, openTitle: "Open", viewTitle: "View")
        style.titleFont = Font.body
        _ = style.buttonTitles(
            open: LocalizedStringResource("Open"),
            view: LocalizedStringResource("View")
        )
        _ = MoreAppsView(
            overrides: [MoreAppsCatalog.boing],
            additional: [],
            sourceBundleIdentifier: "com.ktw.spacey",
            providerToken: nil,
            presentation: .appStoreApp,
            lookup: MoreAppsLookupLocale(country: "us", language: "en_us")
        )
        .moreAppsStyle(style)
        _ = MoreAppsLinkRow(title: "More Apps")
        _ = MoreAppsView(apps: MoreAppsCatalog.builtIn, sourceBundleIdentifier: "com.v2kapps.motometer")

        XCTAssertEqual(UserDefaultsFeedbackStore.defaultIdleInterval, 3600)
        let defaults = UserDefaults(suiteName: "Swift5Feedback.\(UUID().uuidString)")!
        let store = UserDefaultsFeedbackStore(defaults: defaults, idleInterval: 1800)
        XCTAssertEqual(store.idleInterval, 1800)
        XCTAssertFalse(store.rateLimitKey.isEmpty)
        var form = FeedbackFormStyle(messageMinimumHeight: 96)
        form.footnote = "Kept"
        XCTAssertEqual(form.footnote, "Kept")
        XCTAssertNotEqual(form, FeedbackFormStyle.system)
    }
}
