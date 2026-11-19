import KraigWhatsNew
import SwiftUI
import XCTest

@MainActor
final class Swift5WhatsNewTests: XCTestCase {
    func testWhatsNewFromSwift5() {
        let store = MemoryWhatsNewStore()
        let first = WhatsNewTracker(store: store, currentVersion: "1.0")
        XCTAssertEqual(first.peek(), .firstInstall(version: "1.0"))
        XCTAssertFalse(first.peek().shouldShow)
        first.markSeen()

        let upgrade = WhatsNewTracker(store: store, currentVersion: "1.1")
        XCTAssertEqual(upgrade.peek(), .upgrade(from: "1.0", to: "1.1"))
        XCTAssertTrue(upgrade.peek().shouldShow)
        upgrade.markSeen()
        XCTAssertEqual(upgrade.peek(), .sameVersion(version: "1.1"))

        let downgrade = WhatsNewTracker(store: store, currentVersion: "1.0")
        XCTAssertEqual(downgrade.peek(), .downgrade(from: "1.1", to: "1.0"))
        XCTAssertFalse(downgrade.peek().shouldShow)

        let item = WhatsNewItem(id: "notes", title: "Notes", detail: "App supplied", symbolName: "star")
        _ = WhatsNewView(items: [item], dismissTitle: "Done", versionBadge: "2.5", onDismiss: {})
            .whatsNewStyle(WhatsNewStyle(background: Color.clear))
        XCTAssertEqual(WhatsNewVersion.compare("1.2", to: "1.2.0"), .orderedSame)
    }
}
