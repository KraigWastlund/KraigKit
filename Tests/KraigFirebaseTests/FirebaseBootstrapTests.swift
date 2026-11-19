import KraigLogging
import XCTest
@testable import KraigFirebase

@MainActor
final class FirebaseBootstrapTests: XCTestCase {
    func testMissingPlistDoesNotConfigureOrInstallAppCheck() {
        let log = Log(subsystem: "test.firebase", minimumLevel: .info)
        let client = FakeFirebase()
        var installed = false
        let configured = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: false,
            client: client,
            installAppCheckProvider: { installed = true },
            log: log
        )
        XCTAssertFalse(configured)
        XCTAssertFalse(installed)
        XCTAssertEqual(client.configureCount, 0)
        XCTAssertEqual(log.recentEntries.map(\.message), ["firebase configure skipped missing-plist"])
    }

    func testAlreadyConfiguredSkipsFactoryAndSecondConfigure() {
        let log = Log(subsystem: "test.firebase", minimumLevel: .info)
        let client = FakeFirebase()
        client.isConfigured = true
        var installed = false
        let configured = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            installAppCheckProvider: { installed = true },
            log: log
        )
        XCTAssertTrue(configured)
        XCTAssertFalse(installed)
        XCTAssertEqual(client.configureCount, 0)
        XCTAssertEqual(log.recentEntries.map(\.message), ["firebase configure skipped already-configured"])
    }

    func testConfiguresOnceAndInstallsTheAppFactoryFirst() {
        let log = Log(subsystem: "test.firebase", minimumLevel: .info)
        let client = FakeFirebase()
        var events: [String] = []
        let configured = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            installAppCheckProvider: {
                events.append("install")
                XCTAssertEqual(client.configureCount, 0)
            },
            log: log
        )
        events.append(contentsOf: client.events)
        XCTAssertTrue(configured)
        XCTAssertEqual(events, ["install", "configure"])

        var installedAgain = false
        let second = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            installAppCheckProvider: { installedAgain = true },
            log: log
        )
        XCTAssertTrue(second)
        XCTAssertFalse(installedAgain)
        XCTAssertEqual(client.configureCount, 1)
        let lines = log.recentEntries.map(\.message)
        XCTAssertEqual(lines, [
            "firebase configured app-check true",
            "firebase configure skipped already-configured",
        ])
        XCTAssertFalse(lines.joined().contains("AIza"))
        XCTAssertFalse(lines.joined().contains("plist"))
    }

    func testConfigureWithoutAFactoryStillConfigures() {
        let client = FakeFirebase()
        let configured = FirebaseBootstrap.configureIfPossible(
            hasConfiguration: true,
            client: client,
            log: nil
        )
        XCTAssertTrue(configured)
        XCTAssertEqual(client.configureCount, 1)
    }

    func testKraigAppCheckKindAndInstaller() {
        XCTAssertEqual(KraigAppCheck.providerKind(isDebugBuild: true, isSimulator: false), .debug)
        XCTAssertEqual(KraigAppCheck.providerKind(isDebugBuild: false, isSimulator: true), .debug)
        XCTAssertEqual(KraigAppCheck.providerKind(isDebugBuild: false, isSimulator: false), .appAttestWithDeviceCheckFallback)

        var installed = false
        XCTAssertNil(FirebaseBootstrap.resolvedAppCheckInstaller(custom: nil, useKraigAppCheck: false, installDefault: { installed = true }))
        XCTAssertFalse(installed)
        let custom = FirebaseBootstrap.resolvedAppCheckInstaller(custom: { installed = true }, useKraigAppCheck: true, installDefault: { XCTFail("custom wins") })
        custom?()
        XCTAssertTrue(installed)
        var usedDefault = false
        let generated = FirebaseBootstrap.resolvedAppCheckInstaller(custom: nil, useKraigAppCheck: true, installDefault: { usedDefault = true })
        generated?()
        XCTAssertTrue(usedDefault)
    }

    func testBundleWithoutPlistDoesNotStartFirebase() {
        let bundle = Bundle(for: FirebaseBootstrapTests.self)
        XCTAssertFalse(FirebaseBootstrap.hasConfiguration(bundle: bundle))
        XCTAssertEqual(FirebaseBootstrap.plistResourceName, "GoogleService-Info")
        let configured = FirebaseBootstrap.configureIfPossible(bundle: bundle) {
            XCTFail("App Check must not be installed when the plist is missing")
        }
        XCTAssertFalse(configured)
    }
}

@MainActor
private final class FakeFirebase: FirebaseConfiguring {
    var isConfigured = false
    private(set) var configureCount = 0
    private(set) var events: [String] = []

    func configure() {
        configureCount += 1
        events.append("configure")
        isConfigured = true
    }
}
