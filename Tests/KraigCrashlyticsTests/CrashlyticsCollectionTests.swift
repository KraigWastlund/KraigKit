import XCTest
@testable import KraigCrashlytics

final class CrashlyticsCollectionTests: XCTestCase {
    func testCollectionStaysOffForDebugTestsOrOptOut() {
        XCTAssertFalse(CrashlyticsCollection.shouldEnableCollection(isDebug: true, isRunningTests: false, userOptOut: false))
        XCTAssertFalse(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: true, userOptOut: false))
        XCTAssertFalse(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: false, userOptOut: true))
        XCTAssertFalse(CrashlyticsCollection.shouldEnableCollection(isDebug: true, isRunningTests: true, userOptOut: true))
        XCTAssertTrue(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: false, userOptOut: false))
    }

    func testDetectsXCTestEnvironmentArgumentsAndLoadedBundle() {
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests(
            environment: ["XCTestConfigurationFilePath": "/tmp/config"],
            arguments: [],
            xcTestLoaded: false
        ))
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests(
            environment: ["XCInjectBundleInto": "App"],
            arguments: [],
            xcTestLoaded: false
        ))
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests(
            environment: ["SWIFT_TESTING": "1"],
            arguments: [],
            xcTestLoaded: false
        ))
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests(
            environment: [:],
            arguments: ["/tmp/Runner.xctest"],
            xcTestLoaded: false
        ))
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests(
            environment: [:],
            arguments: [],
            xcTestLoaded: true
        ))
        XCTAssertFalse(CrashlyticsCollection.isRunningUnderTests(
            environment: ["HOME": "/Users/example"],
            arguments: ["App"],
            xcTestLoaded: false
        ))
    }

    func testThisProcessCountsAsATestRun() {
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests)
        XCTAssertEqual(CrashlyticsCollection.infoPlistKey, "FirebaseCrashlyticsCollectionEnabled")
        _ = CrashlyticsCollection.isDebugBuild
    }
}
