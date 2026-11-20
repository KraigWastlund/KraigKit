import KraigFeedback
import KraigMoreApps
import SwiftUI
import XCTest

@MainActor
final class Swift5MoreAppsTests: XCTestCase {
    func testMoreAppsFromSwift5() {
        XCTAssertEqual(MoreAppsCatalog.builtIn.count, 3)
        XCTAssertEqual(MoreAppsCampaign.token(sourceSlug: "boing"), "boing-moreapps")
        let hidden = MoreAppsCatalog.entries(hiding: "com.ktw.boing")
        XCTAssertFalse(hidden.contains { $0.bundleIdentifier == "com.ktw.boing" })
        XCTAssertEqual(hidden.count, 2)
        var style = MoreAppsStyle(tint: Color.accentColor, rowBackground: Color.clear)
        style.titleFont = Font.body
        _ = MoreAppsView(
            overrides: [MoreAppsCatalog.boing],
            additional: [],
            sourceBundleIdentifier: "com.ktw.spacey",
            providerToken: nil
        )
        .moreAppsStyle(style)
        .moreAppsOverlay(isPresented: .constant(false), sourceBundleIdentifier: "com.ktw.spacey")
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
