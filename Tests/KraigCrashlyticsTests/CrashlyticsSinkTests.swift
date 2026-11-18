import Foundation
import KraigLogging
import XCTest
@testable import KraigCrashlytics

final class CrashlyticsSinkTests: XCTestCase {
    func testBreadcrumbsStartAtInfo() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)
        let base = Date(timeIntervalSince1970: 0)
        sink.log(entry(level: .debug, message: "debug-line", timestamp: base))
        sink.log(entry(level: .info, message: "info-line", timestamp: base))
        sink.log(entry(level: .warning, message: "warn-line", timestamp: base))
        sink.log(entry(level: .error, message: "error-line", timestamp: base))
        sink.log(entry(level: .fault, message: "fault-line", timestamp: base))

        XCTAssertEqual(client.logs, [
            "[info] [network] Session.swift:12 info-line",
            "[warning] [network] Session.swift:12 warn-line",
            "[error] [network] Session.swift:12 error-line",
            "[fault] [network] Session.swift:12 fault-line",
        ])
    }

    func testRecordBuildsANonFatalWithoutTheOriginalUserInfo() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)
        sink.record(LoggedError(
            domain: "TestDomain",
            code: 9,
            message: "save failed",
            category: "persistence",
            fileID: "App/Store.swift",
            function: "save()",
            line: 4
        ))
        XCTAssertEqual(client.nonFatals.count, 1)
        XCTAssertEqual(client.nonFatals[0].domain, "TestDomain")
        XCTAssertEqual(client.nonFatals[0].code, 9)
        XCTAssertEqual(client.nonFatals[0].message, "save failed")
        XCTAssertEqual(client.nonFatals[0].userInfo["category"], "persistence")
        XCTAssertEqual(client.nonFatals[0].userInfo["source"], "App/Store.swift:4")
        XCTAssertEqual(client.nonFatals[0].userInfo.count, 2)
    }

    func testLogForwardsRedactedLinesAndRecordedErrors() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)
        let log = Log(subsystem: "test.crashlytics", minimumLevel: .debug, sinks: [sink])
        log.debug("hidden detail", category: "lifecycle")
        log.info("ready \( "Ada")", category: "lifecycle")
        log.record(
            error: NSError(
                domain: "TestDomain",
                code: 4,
                userInfo: [
                    NSLocalizedDescriptionKey: "token=abcdef",
                    "email": "ada@example.com",
                ]
            ),
            category: "network"
        )

        XCTAssertEqual(client.logs.count, 2)
        XCTAssertTrue(client.logs[0].contains("[info]"))
        XCTAssertTrue(client.logs[0].contains("[lifecycle]"))
        XCTAssertTrue(client.logs[0].contains(LogRedactor.privatePlaceholder))
        XCTAssertFalse(client.logs[0].contains("Ada"))
        let breadcrumbText = client.logs.joined(separator: "\n")
        XCTAssertFalse(breadcrumbText.contains("hidden detail"))
        XCTAssertFalse(breadcrumbText.contains("abcdef"))
        XCTAssertFalse(breadcrumbText.contains("ada@example.com"))

        XCTAssertEqual(client.nonFatals.count, 1)
        XCTAssertEqual(client.nonFatals[0].domain, "TestDomain")
        XCTAssertEqual(client.nonFatals[0].code, 4)
        XCTAssertFalse(client.nonFatals[0].message.contains("abcdef"))
        XCTAssertFalse(client.nonFatals[0].message.contains("ada@example.com"))
        XCTAssertFalse(client.nonFatals[0].userInfo.values.joined().contains("ada@example.com"))
    }

    func testUserIDAndCustomValues() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)
        sink.setUserID("install-id")
        sink.setUserID(nil)
        sink.setCustomValue(.string("Home"), forKey: "screen")
        sink.setCustomValue(.bool(true), forKey: "signed_in")
        sink.setCustomValue(.int(12), forKey: "level_id")
        sink.setCustomValue(.double(1.5), forKey: "duration")
        sink.setCustomValue(.string("Board.swift"), forKey: "filename")
        sink.setCustomValue(.string("Ada"), forKey: "displayName")
        sink.setCustomValue(.int(5_555_555_555), forKey: "phone")
        sink.setCustomValue(.string("ping ada@example.com"), forKey: "note")
        sink.setCustomValue(nil, forKey: "screen")

        XCTAssertEqual(client.userIDs, ["install-id", nil])
        XCTAssertEqual(client.custom["screen"] ?? [], [.string("Home"), nil])
        XCTAssertEqual(client.custom["signed_in"] ?? [], [.bool(true)])
        XCTAssertEqual(client.custom["level_id"] ?? [], [.int(12)])
        XCTAssertEqual(client.custom["duration"] ?? [], [.double(1.5)])
        XCTAssertEqual(client.custom["filename"] ?? [], [.string("Board.swift")])
        XCTAssertEqual(client.custom["displayName"] ?? [], [.string(LogRedactor.privatePlaceholder)])
        XCTAssertEqual(client.custom["phone"] ?? [], [.string(LogRedactor.privatePlaceholder)])
        XCTAssertEqual(client.custom["note"] ?? [], [.string("ping \(LogRedactor.emailPlaceholder)")])
    }

    func testApplyCollectionPolicyUsesTheGates() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)

        sink.applyCollectionPolicy(userOptOut: false, isDebug: false, isRunningTests: false)
        sink.applyCollectionPolicy(userOptOut: true, isDebug: false, isRunningTests: false)
        sink.applyCollectionPolicy(userOptOut: false, isDebug: true, isRunningTests: false)
        sink.applyCollectionPolicy(userOptOut: false, isDebug: false, isRunningTests: true)
        sink.setCollectionEnabled(true)

        XCTAssertEqual(client.collection, [true, false, false, false, true])
    }

    func testPolicyBeforeConfigureIsDeferredUntilFirebaseIsConfigured() {
        let client = GatedCrashlytics()
        let sink = CrashlyticsSink(client: client)
        let log = Log(subsystem: "test.crashlytics", minimumLevel: .info)
        sink.applyCollectionPolicy(userOptOut: true, isDebug: false, isRunningTests: false, log: log)
        XCTAssertEqual(client.collection, [])
        XCTAssertTrue(log.recentEntries.map(\.message).contains("crashlytics collection policy deferred firebase-not-configured"))

        client.ready = true
        FirebaseConfiguredHook.notify()
        XCTAssertEqual(client.collection, [false])
    }

    func testDefaultPolicyDisablesCollectionUnderTests() {
        let client = FakeCrashlytics()
        let sink = CrashlyticsSink(client: client)
        sink.applyCollectionPolicy(userOptOut: false)
        XCTAssertEqual(client.collection, [false])
    }

    private func entry(level: LogLevel, message: String, timestamp: Date) -> LogEntry {
        LogEntry(
            timestamp: timestamp,
            level: level,
            category: "network",
            message: message,
            fileID: "App/Session.swift",
            function: "load()",
            line: 12
        )
    }
}

private final class GatedCrashlytics: CrashlyticsRecording, @unchecked Sendable {
    var ready = false
    var acceptsCollectionChanges: Bool { ready }
    private let lock = NSLock()
    private var storedCollection: [Bool] = []

    func log(_ message: String) {}
    func record(nonFatal: CrashlyticsNonFatal) {}
    func setUserID(_ userID: String?) {}
    func setCustomValue(_ value: CrashlyticsValue?, forKey key: String) {}
    func setCollectionEnabled(_ enabled: Bool) {
        lock.lock()
        storedCollection.append(enabled)
        lock.unlock()
    }

    var collection: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return storedCollection
    }
}

private final class FakeCrashlytics: CrashlyticsRecording, @unchecked Sendable {
    private let lock = NSLock()
    private var storedLogs: [String] = []
    private var storedNonFatals: [CrashlyticsNonFatal] = []
    private var storedUserIDs: [String?] = []
    private var storedCustom: [String: [CrashlyticsValue?]] = [:]
    private var storedCollection: [Bool] = []

    func log(_ message: String) {
        lock.lock()
        storedLogs.append(message)
        lock.unlock()
    }

    func record(nonFatal: CrashlyticsNonFatal) {
        lock.lock()
        storedNonFatals.append(nonFatal)
        lock.unlock()
    }

    func setUserID(_ userID: String?) {
        lock.lock()
        storedUserIDs.append(userID)
        lock.unlock()
    }

    func setCustomValue(_ value: CrashlyticsValue?, forKey key: String) {
        lock.lock()
        storedCustom[key, default: []].append(value)
        lock.unlock()
    }

    func setCollectionEnabled(_ enabled: Bool) {
        lock.lock()
        storedCollection.append(enabled)
        lock.unlock()
    }

    var logs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storedLogs
    }

    var nonFatals: [CrashlyticsNonFatal] {
        lock.lock()
        defer { lock.unlock() }
        return storedNonFatals
    }

    var userIDs: [String?] {
        lock.lock()
        defer { lock.unlock() }
        return storedUserIDs
    }

    var custom: [String: [CrashlyticsValue?]] {
        lock.lock()
        defer { lock.unlock() }
        return storedCustom
    }

    var collection: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return storedCollection
    }
}
