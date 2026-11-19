import KraigFirebase
import KraigLogging
import XCTest

@MainActor
final class Swift5FirebaseTests: XCTestCase {
    func testFirebaseBootstrapFromSwift5() {
        let bundle = Bundle(for: Swift5FirebaseTests.self)
        XCTAssertFalse(FirebaseBootstrap.hasConfiguration(bundle: bundle))
        XCTAssertEqual(FirebaseBootstrap.plistResourceName, "GoogleService-Info")
        XCTAssertEqual(KraigAppCheck.providerKind(isDebugBuild: false, isSimulator: false), .appAttestWithDeviceCheckFallback)

        let log = Log(subsystem: "client.test", minimumLevel: .debug)
        let client = Swift5FakeFirebase()
        let skipped = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: false,
            client: client,
            installAppCheckProvider: { client.installed = true },
            log: log
        )
        XCTAssertFalse(skipped)
        XCTAssertFalse(client.installed)
        XCTAssertEqual(client.configureCount, 0)

        let started = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            installAppCheckProvider: { client.installed = true },
            log: log
        )
        XCTAssertTrue(started)
        XCTAssertTrue(client.installed)
        XCTAssertEqual(client.configureCount, 1)

        let again = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            installAppCheckProvider: { client.installedAgain = true },
            log: log
        )
        XCTAssertTrue(again)
        XCTAssertFalse(client.installedAgain)
        XCTAssertEqual(client.configureCount, 1)

        let live = FirebaseBootstrap.configureIfPossible(bundle: bundle, log: log)
        XCTAssertFalse(live)
        let lines = log.recentEntries.map(\.message).joined(separator: " ")
        XCTAssertTrue(lines.contains("missing-plist"))
        XCTAssertTrue(lines.contains("firebase configured app-check true"))
        XCTAssertFalse(lines.contains("AIza"))
    }
}

@MainActor
private final class Swift5FakeFirebase: FirebaseConfiguring {
    var isConfigured = false
    var configureCount = 0
    var installed = false
    var installedAgain = false

    func configure() {
        configureCount += 1
        isConfigured = true
    }
}
