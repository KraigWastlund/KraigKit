import Foundation
import XCTest
@testable import KraigLogging

final class LogTests: XCTestCase {
    func testUnmarkedStringsStayPrivateAndNumbersStayClear() {
        let title = "Ada Lovelace"
        let message: LogMessage = "finished \(title) moves \(3) won \(true) id \("level-12", privacy: .public)"
        XCTAssertEqual(
            message.rendered,
            "finished \(LogRedactor.privatePlaceholder) moves 3 won true id level-12"
        )
        XCTAssertFalse(message.rendered.contains(title))
    }

    func testRedactedWrapperAndNilString() {
        let title = "User Typed Title"
        let missing: String? = nil
        let message: LogMessage = "title \(Redacted(title)) missing \(missing)"
        XCTAssertEqual(message.rendered, "title \(LogRedactor.privatePlaceholder) missing nil")
        XCTAssertFalse(message.rendered.contains(title))
        XCTAssertEqual(Redacted(title).description, LogRedactor.privatePlaceholder)
    }

    func testLiteralEmailIsRedacted() {
        let message: LogMessage = "contact ada@example.com"
        XCTAssertEqual(message.rendered, "contact \(LogRedactor.emailPlaceholder)")
    }

    func testPublicInterpolationStillStripsSecrets() {
        let message: LogMessage = "reach \("ada@example.com", privacy: .public) token \("token=abcdef", privacy: .redacted)"
        XCTAssertFalse(message.rendered.contains("ada@example.com"))
        XCTAssertFalse(message.rendered.contains("abcdef"))
        XCTAssertTrue(message.rendered.contains(LogRedactor.emailPlaceholder))
        XCTAssertTrue(message.rendered.contains(LogRedactor.privatePlaceholder))
    }

    func testMinimumLevelFiltersConsoleSinkAndBuffer() {
        let sink = RecordingSink()
        let log = Log(subsystem: "test.logging", minimumLevel: .warning, recentEntryLimit: 10, sinks: [sink])
        log.debug("debug-line", category: "lifecycle")
        log.info("info-line", category: "lifecycle")
        log.warning("warn-line", category: "network")
        log.error("error-line", category: "network")
        log.fault("fault-line", category: "network")

        XCTAssertEqual(sink.entries.map(\.level), [.warning, .error, .fault])
        XCTAssertEqual(sink.entries.map(\.message), ["warn-line", "error-line", "fault-line"])
        XCTAssertEqual(log.recentEntries.map(\.message), ["warn-line", "error-line", "fault-line"])
        XCTAssertEqual(log.recentEntries.map(\.category), ["network", "network", "network"])
    }

    func testFilteredLineDoesNotBuildTheMessage() {
        let log = Log(subsystem: "test.logging", minimumLevel: .error)
        let flag = BuildFlag()
        log.debug({ () -> LogMessage in
            flag.built = true
            return "hidden"
        }(), category: "lifecycle")
        XCTAssertFalse(flag.built)
        XCTAssertTrue(log.recentEntries.isEmpty)
    }

    func testChangingMinimumLevel() {
        let log = Log(subsystem: "test.logging", minimumLevel: .debug)
        log.debug("kept", category: .general)
        log.minimumLevel = .fault
        log.error("dropped", category: .general)
        log.fault("kept-fault", category: .general)
        XCTAssertEqual(log.recentEntries.map(\.message), ["kept", "kept-fault"])
    }

    func testRingBufferDropsOldestAndStoresRedactedText() {
        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let log = Log(subsystem: "test.logging", recentEntryLimit: 3, now: { fixed })
        log.info("one", category: "session")
        log.info("two", category: "session")
        log.info("three", category: "session")
        log.info("email \("ada@example.com", privacy: .public)", category: "session")
        log.info("five", category: "session")

        let entries = log.recentEntries
        XCTAssertEqual(entries.map(\.message), [
            "three",
            "email \(LogRedactor.emailPlaceholder)",
            "five",
        ])
        XCTAssertTrue(entries.allSatisfy { $0.timestamp == fixed })
        XCTAssertFalse(entries.contains { $0.message.contains("ada@example.com") })
        XCTAssertFalse(entries.contains { $0.message.contains("one") })
    }

    func testZeroAndNegativeLimitsDisableTheBuffer() {
        let zero = Log(subsystem: "test.logging", recentEntryLimit: 0)
        zero.info("one", category: "session")
        XCTAssertEqual(zero.recentEntryLimit, 0)
        XCTAssertTrue(zero.recentEntries.isEmpty)

        let negative = Log(subsystem: "test.logging", recentEntryLimit: -4)
        negative.info("one", category: "session")
        XCTAssertEqual(negative.recentEntryLimit, 0)
        XCTAssertTrue(negative.recentEntries.isEmpty)
    }

    func testClearAndLateSink() {
        let log = Log(subsystem: "test.logging", recentEntryLimit: 5)
        log.info("before", category: "session")
        log.clearRecentEntries()
        XCTAssertTrue(log.recentEntries.isEmpty)

        let sink = RecordingSink()
        log.addSink(sink)
        log.info("after", category: "session")
        XCTAssertEqual(sink.entries.map(\.message), ["after"])
        XCTAssertEqual(log.recentEntries.map(\.message), ["after"])
    }

    func testRecordForwardsRedactedErrorAndDropsUserInfo() {
        let sink = RecordingSink()
        let log = Log(subsystem: "test.logging", minimumLevel: .debug, sinks: [sink])
        let error = NSError(
            domain: "TestDomain",
            code: 7,
            userInfo: [
                NSLocalizedDescriptionKey: "mailbox ada@example.com",
                "token": "abcdef",
                "email": "ada@example.com",
            ]
        )
        log.record(error: error, category: "network")

        XCTAssertEqual(sink.errors.count, 1)
        let recorded = sink.errors[0]
        XCTAssertEqual(recorded.domain, "TestDomain")
        XCTAssertEqual(recorded.code, 7)
        XCTAssertEqual(recorded.category, "network")
        XCTAssertEqual(recorded.message, "mailbox \(LogRedactor.emailPlaceholder)")
        XCTAssertFalse(recorded.summary.contains("abcdef"))
        XCTAssertFalse(recorded.message.contains("ada@example.com"))
        XCTAssertEqual(log.recentEntries.map(\.message), [recorded.summary])
        XCTAssertEqual(log.recentEntries.map(\.level), [.error])
        XCTAssertEqual(sink.entries.count, 1)
    }

    func testExplicitRecordMessageReplacesTheDescription() {
        let sink = RecordingSink()
        let log = Log(subsystem: "test.logging", sinks: [sink])
        let error = NSError(
            domain: "TestDomain",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "failed for Ada Lovelace"]
        )
        log.record(error: error, category: "persistence", message: "save failed")
        XCTAssertEqual(sink.errors.map(\.message), ["save failed"])
        XCTAssertFalse(sink.errors[0].summary.contains("Ada"))
    }

    func testRecordStillForwardsWhenTheErrorLineIsFiltered() {
        let sink = RecordingSink()
        let log = Log(subsystem: "test.logging", minimumLevel: .fault, sinks: [sink])
        log.error("nope", category: "persistence")
        log.record(
            error: NSError(domain: "TestDomain", code: 2, userInfo: [NSLocalizedDescriptionKey: "boom"]),
            category: "persistence"
        )
        XCTAssertTrue(sink.entries.isEmpty)
        XCTAssertEqual(sink.errors.map(\.message), ["boom"])
        XCTAssertEqual(log.recentEntries.count, 1)
        XCTAssertEqual(log.recentEntries[0].level, .error)
    }

    func testLogFromABackgroundThread() {
        let log = Log(subsystem: "test.logging")
        let finished = expectation(description: "background log")
        DispatchQueue.global().async {
            log.info("background \(1)", category: "lifecycle")
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        XCTAssertEqual(log.recentEntries.map(\.message), ["background 1"])
    }

    func testConcurrentLoggingKeepsEveryLine() {
        let log = Log(subsystem: "test.logging", recentEntryLimit: 200)
        DispatchQueue.concurrentPerform(iterations: 50) { index in
            log.info("item \(index)", category: "lifecycle")
        }
        XCTAssertEqual(log.recentEntries.count, 50)
    }

    func testLevelsAreOrdered() {
        XCTAssertLessThan(LogLevel.debug, LogLevel.info)
        XCTAssertLessThan(LogLevel.info, LogLevel.warning)
        XCTAssertLessThan(LogLevel.warning, LogLevel.error)
        XCTAssertLessThan(LogLevel.error, LogLevel.fault)
        XCTAssertEqual(LogLevel.allCases.map(\.description), ["debug", "info", "warning", "error", "fault"])
    }
}

private final class BuildFlag: @unchecked Sendable {
    var built = false
}

private final class RecordingSink: LogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var storedEntries: [LogEntry] = []
    private var storedErrors: [LoggedError] = []

    func log(_ entry: LogEntry) {
        lock.lock()
        storedEntries.append(entry)
        lock.unlock()
    }

    func record(_ error: LoggedError) {
        lock.lock()
        storedErrors.append(error)
        lock.unlock()
    }

    var entries: [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storedEntries
    }

    var errors: [LoggedError] {
        lock.lock()
        defer { lock.unlock() }
        return storedErrors
    }
}
