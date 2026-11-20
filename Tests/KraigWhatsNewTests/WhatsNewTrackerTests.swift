import SwiftUI
import XCTest
@testable import KraigWhatsNew

@MainActor
final class WhatsNewTrackerTests: XCTestCase {
    func testFreshInstallDoesNotShow() {
        let tracker = WhatsNewTracker(store: MemoryWhatsNewStore(), currentVersion: "2.0")
        let occasion = tracker.peek()
        XCTAssertEqual(occasion, .firstInstall(version: "2.0"))
        XCTAssertFalse(occasion.shouldShow)
        tracker.markSeen()
        XCTAssertEqual(tracker.peek(), .sameVersion(version: "2.0"))
        XCTAssertFalse(tracker.peek().shouldShow)
    }

    func testUpgradeShowsOnce() {
        let store = MemoryWhatsNewStore(version: "1.4")
        let tracker = WhatsNewTracker(store: store, currentVersion: "1.10")
        let occasion = tracker.peek()
        XCTAssertEqual(occasion, .upgrade(from: "1.4", to: "1.10"))
        XCTAssertTrue(occasion.shouldShow)
        tracker.markSeen()
        XCTAssertEqual(tracker.peek(), .sameVersion(version: "1.10"))
        XCTAssertFalse(tracker.peek().shouldShow)
        XCTAssertEqual(store.version, "1.10")
    }

    func testSameVersionIncludingTrailingZero() {
        let tracker = WhatsNewTracker(store: MemoryWhatsNewStore(version: "1.2.0"), currentVersion: "1.2")
        XCTAssertEqual(tracker.peek(), .sameVersion(version: "1.2"))
        XCTAssertFalse(tracker.peek().shouldShow)
        XCTAssertEqual(WhatsNewVersion.compare("1.2", to: "1.2.0"), .orderedSame)
    }

    func testDowngradeDoesNotShow() {
        let tracker = WhatsNewTracker(store: MemoryWhatsNewStore(version: "3.0"), currentVersion: "2.9")
        let occasion = tracker.peek()
        XCTAssertEqual(occasion, .downgrade(from: "3.0", to: "2.9"))
        XCTAssertFalse(occasion.shouldShow)
    }

    func testPrivacyManifestDeclaresUserDefaults() {
        let text = ModulePrivacyManifest.text
        XCTAssertTrue(text.contains("NSPrivacyAccessedAPICategoryUserDefaults"))
        XCTAssertTrue(text.contains("CA92.1"))
        XCTAssertTrue(text.contains("<key>NSPrivacyTracking</key>"))
        XCTAssertTrue(text.contains("<false/>"))
        XCTAssertFalse(text.contains("<true/>"))
    }

    func testUserDefaultsStore() {
        let defaults = UserDefaults(suiteName: "KraigWhatsNewTests.\(UUID().uuidString)")!
        let store = UserDefaultsWhatsNewStore(defaults: defaults)
        XCTAssertNil(store.lastSeenVersion())
        store.setLastSeenVersion("4.1")
        XCTAssertEqual(UserDefaultsWhatsNewStore(defaults: defaults).lastSeenVersion(), "4.1")
        store.setLastSeenVersion(nil)
        XCTAssertNil(store.lastSeenVersion())
    }

    func testPlainViewAcceptsAppItems() {
        let items = [WhatsNewItem(id: "1", title: "Faster saves", detail: "Saves finish sooner")]
        let view = WhatsNewView(title: "Updates", items: items, dismissTitle: "Close", onDismiss: {})
        XCTAssertEqual(items.first?.title, "Faster saves")
        _ = view.body
        XCTAssertNil(WhatsNewStyle.system.tint)
        XCTAssertNil(WhatsNewStyle.system.background)
        XCTAssertNil(WhatsNewStyle.system.foreground)
        XCTAssertNil(WhatsNewStyle.system.secondary)
        XCTAssertNil(WhatsNewStyle.system.rowBackground)
        XCTAssertEqual(WhatsNewStyle.system.iconWidth, 28)
        XCTAssertNil(WhatsNewStyle.system.versionBadgeFont)
        XCTAssertNil(WhatsNewStyle.system.versionBadgeForeground)
        XCTAssertNil(WhatsNewStyle.system.versionBadgeBackground)
        let sheetColor = Color.gray
        let rowColor = Color.white
        XCTAssertEqual(WhatsNewView.rowBackground(for: WhatsNewStyle(background: sheetColor)), sheetColor)
        XCTAssertEqual(
            WhatsNewView.rowBackground(for: WhatsNewStyle(background: sheetColor, rowBackground: rowColor)),
            rowColor
        )
        _ = view.whatsNewStyle(WhatsNewStyle(tint: Color.accentColor))
        XCTAssertFalse(view.showsCustomHeader)
        XCTAssertFalse(WhatsNewView.hidesSystemScrollBackground(.system))
        XCTAssertTrue(WhatsNewView.hidesSystemScrollBackground(WhatsNewStyle(background: Color.gray)))

        let iconItem = WhatsNewItem(id: "2", title: "Icon", symbolName: "star", iconColor: Color.red)
        XCTAssertEqual(iconItem.symbolName, "star")
        XCTAssertNil(iconItem.icon)
        let headed = WhatsNewView(items: [iconItem], versionBadge: "1.2", header: { Text("Hello") })
        XCTAssertTrue(headed.showsCustomHeader)
    }
}
