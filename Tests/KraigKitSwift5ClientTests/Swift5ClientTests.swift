import Foundation
import KraigCrashlytics
import KraigLogging
import XCTest

/// Compiles as Swift 5 and calls the public API the way an app still on Swift 5 would.
final class Swift5ClientTests: XCTestCase {
    func testLoggingAPIFromSwift5() {
        let name = "Ada Lovelace"
        let message: LogMessage = "player \(name) score \(9) title \(Redacted("typed title"))"
        XCTAssertFalse(message.rendered.contains(name))
        XCTAssertFalse(message.rendered.contains("typed title"))
        XCTAssertTrue(message.rendered.contains("score 9"))
        XCTAssertEqual(message.description, message.rendered)

        let visible: LogMessage = "id \("level-12", privacy: .public) mail \("ada@example.com", privacy: .public)"
        XCTAssertTrue(visible.rendered.contains("level-12"))
        XCTAssertFalse(visible.rendered.contains("ada@example.com"))
        XCTAssertEqual(LogRedactor.render("secret", privacy: .redacted), "<private>")
        XCTAssertLessThan(LogLevel.debug, LogLevel.fault)
        XCTAssertEqual(LogCategory.general.rawValue, "general")

        let sink = Swift5MemorySink()
        let log = Log(
            subsystem: "client.test",
            minimumLevel: .info,
            recentEntryLimit: 4,
            sinks: [sink]
        )
        log.debug("hidden", category: "lifecycle")
        log.info("visible", category: LogCategory("lifecycle"))
        log.warning("careful", category: .general)
        log.log(.error, "broken", category: "persistence")
        log.fault("fatal", category: "lifecycle")
        XCTAssertFalse(log.recentEntries.contains { $0.message.contains("hidden") })
        XCTAssertEqual(sink.entries.map { $0.level }, [.info, .warning, .error, .fault])

        log.record(error: Swift5ClientError.sample, category: "persistence", message: "save failed")
        XCTAssertEqual(sink.errors.count, 1)
        XCTAssertEqual(sink.errors[0].message, "save failed")
        XCTAssertFalse(sink.errors[0].message.contains("@"))

        let entry = LogEntry(
            timestamp: Date(timeIntervalSince1970: 0),
            level: .info,
            category: "lifecycle",
            message: "manual",
            fileID: "Client/App.swift",
            function: "start()",
            line: 1
        )
        sink.log(entry)
        log.clearRecentEntries()
        XCTAssertTrue(log.recentEntries.isEmpty)
        XCTAssertEqual(log.subsystem, "client.test")
        XCTAssertEqual(log.recentEntryLimit, 4)
    }

    func testCrashlyticsAPIFromSwift5() {
        let client = Swift5CrashlyticsClient()
        let sink = CrashlyticsSink(client: client, minimumBreadcrumbLevel: .warning)
        sink.setUserID("install-id")
        sink.setUserID(nil)
        sink.setCustomValue(.string("Home"), forKey: "screen")
        sink.setCustomValue(.bool(false), forKey: "signed_in")
        sink.setCustomValue(nil, forKey: "screen")
        sink.setCollectionEnabled(false)
        sink.applyCollectionPolicy(userOptOut: false, isDebug: false, isRunningTests: false)
        sink.applyCollectionPolicy(userOptOut: true, isDebug: false, isRunningTests: false)

        XCTAssertEqual(CrashlyticsCollection.shouldEnableCollection(isDebug: true, isRunningTests: false, userOptOut: false), false)
        XCTAssertEqual(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: true, userOptOut: false), false)
        XCTAssertEqual(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: false, userOptOut: true), false)
        XCTAssertEqual(CrashlyticsCollection.shouldEnableCollection(isDebug: false, isRunningTests: false, userOptOut: false), true)
        XCTAssertEqual(CrashlyticsCollection.infoPlistKey, "FirebaseCrashlyticsCollectionEnabled")
        XCTAssertTrue(CrashlyticsCollection.isRunningUnderTests)
        XCTAssertEqual(client.userIDs, ["install-id", nil])
        XCTAssertEqual(client.collection, [false, true, false])

        let log = Log(subsystem: "client.test", minimumLevel: .debug, sinks: [sink])
        log.info("info-line", category: "lifecycle")
        log.warning("warn-line", category: "lifecycle")
        XCTAssertEqual(client.messages.count, 1)
        XCTAssertTrue(client.messages[0].contains("[warning] [lifecycle]"))
        XCTAssertTrue(client.messages[0].contains("Swift5ClientTests.swift"))
        XCTAssertTrue(client.messages[0].contains("warn-line"))
        XCTAssertFalse(client.messages[0].contains("info-line"))

        let logged = LoggedError(
            domain: "Client",
            code: 1,
            message: "failed",
            category: "network",
            fileID: "Client/App.swift",
            function: "load()",
            line: 8
        )
        sink.record(logged)
        XCTAssertEqual(client.nonFatals.count, 1)
        XCTAssertEqual(client.nonFatals[0].domain, "Client")
        XCTAssertEqual(client.nonFatals[0].message, "failed")
    }
}

private enum Swift5ClientError: Error {
    case sample
}

private final class Swift5MemorySink: LogSink, @unchecked Sendable {
    var entries: [LogEntry] = []
    var errors: [LoggedError] = []

    func log(_ entry: LogEntry) {
        entries.append(entry)
    }

    func record(_ error: LoggedError) {
        errors.append(error)
    }
}

private final class Swift5CrashlyticsClient: CrashlyticsRecording, @unchecked Sendable {
    var messages: [String] = []
    var nonFatals: [CrashlyticsNonFatal] = []
    var userIDs: [String?] = []
    var collection: [Bool] = []

    func log(_ message: String) {
        messages.append(message)
    }

    func record(nonFatal: CrashlyticsNonFatal) {
        nonFatals.append(nonFatal)
    }

    func setUserID(_ userID: String?) {
        userIDs.append(userID)
    }

    func setCustomValue(_ value: CrashlyticsValue?, forKey key: String) {}

    func setCollectionEnabled(_ enabled: Bool) {
        collection.append(enabled)
    }
}
