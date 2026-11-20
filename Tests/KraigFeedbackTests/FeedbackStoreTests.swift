import XCTest
@testable import KraigFeedback

@MainActor
final class FeedbackStoreTests: XCTestCase {
    func testRateLimitKeyRotatesAfterIdle() {
        let defaults = UserDefaults(suiteName: "KraigFeedbackTests.\(UUID().uuidString)")!
        var moment = Date(timeIntervalSince1970: 1_700_000_000)
        let store = UserDefaultsFeedbackStore(defaults: defaults, idleInterval: 3600, now: { moment })
        XCTAssertEqual(store.idleInterval, 3600)
        XCTAssertEqual(UserDefaultsFeedbackStore.defaultIdleInterval, 3600)

        let first = store.rateLimitKey
        XCTAssertFalse(first.isEmpty)
        moment = moment.addingTimeInterval(3599)
        XCTAssertEqual(store.rateLimitKey, first)
        let persisted = UserDefaultsFeedbackStore(defaults: defaults, idleInterval: 3600, now: { moment }).rateLimitKey
        XCTAssertEqual(persisted, first)

        moment = moment.addingTimeInterval(3600)
        let rotated = store.rateLimitKey
        XCTAssertNotEqual(rotated, first)
        XCTAssertFalse(rotated.isEmpty)
    }

    func testRateLimitKeyWithoutATimestampIsReplaced() {
        let defaults = UserDefaults(suiteName: "KraigFeedbackTests.\(UUID().uuidString)")!
        defaults.set("lifetime-id", forKey: "KraigFeedback.rateLimitKey")
        let store = UserDefaultsFeedbackStore(defaults: defaults, idleInterval: 10, now: { Date(timeIntervalSince1970: 1_700_000_000) })
        let key = store.rateLimitKey
        XCTAssertNotEqual(key, "lifetime-id")
        XCTAssertEqual(store.rateLimitKey, key)
    }

    func testCustomIdleInterval() {
        let defaults = UserDefaults(suiteName: "KraigFeedbackTests.\(UUID().uuidString)")!
        var moment = Date(timeIntervalSince1970: 1_700_000_000)
        let store = UserDefaultsFeedbackStore(defaults: defaults, idleInterval: 10, now: { moment })
        let first = store.rateLimitKey
        moment = moment.addingTimeInterval(10)
        XCTAssertNotEqual(store.rateLimitKey, first)
    }

    func testPrivacyManifestDeclaresUserDefaults() {
        assertUserDefaultsPrivacyManifest(ModulePrivacyManifest.text)
    }
}

func assertUserDefaultsPrivacyManifest(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(text.contains("NSPrivacyAccessedAPICategoryUserDefaults"), file: file, line: line)
    XCTAssertTrue(text.contains("CA92.1"), file: file, line: line)
    XCTAssertTrue(text.contains("<key>NSPrivacyTracking</key>"), file: file, line: line)
    XCTAssertTrue(text.contains("<false/>"), file: file, line: line)
    XCTAssertFalse(text.contains("<true/>"), file: file, line: line)
}
