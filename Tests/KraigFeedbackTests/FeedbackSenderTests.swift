import KraigLogging
import XCTest
@testable import KraigFeedback

@MainActor
final class FeedbackSenderTests: XCTestCase {
    func testPrepareKeepsLinesAndStripsEmail() {
        let prepared = FeedbackMessage.prepare("Button stuck\nada@example.com\n")
        XCTAssertEqual(prepared, "Button stuck\n<redacted-email>")
        XCTAssertNil(FeedbackMessage.prepare("  \n"))
    }

    func testSuccessClearsTheDraftAndFailureKeepsIt() async {
        let log = makeLog()
        log.info("launch", category: "lifecycle")
        let transport = FakeTransport()
        let store = MemoryFeedbackStore(draft: "Button stuck\nada@example.com", rateLimitKey: "rate-key-abc12345")
        let sender = makeSender(log: log, transport: transport, store: store)

        let sent = await sender.submit()
        assertSubmit(sent, equals: .success(()))
        XCTAssertEqual(sender.draft, "")
        XCTAssertEqual(store.draft, "")
        XCTAssertEqual(sender.status, .sent)
        XCTAssertEqual(transport.payloads.count, 1)
        let payload = transport.payloads[0]
        XCTAssertEqual(payload.report.message, "Button stuck\n<redacted-email>")
        XCTAssertEqual(payload.report.logs.count, 1)
        XCTAssertEqual(payload.report.logs[0].message, "launch")
        XCTAssertEqual(payload.report.device.deviceModel, "iPhone17,2")
        XCTAssertEqual(payload.report.device.channel, .testflight)
        XCTAssertFalse(payload.report.message.contains("rate-key-abc12345"))
        XCTAssertEqual(payload.rateLimitKey, "rate-key-abc12345")
        XCTAssertNil(payload.wire["name"])
        let lines = log.recentEntries.map(\.message).joined(separator: " ")
        XCTAssertTrue(lines.contains("feedback submit sent channel testflight"))
        XCTAssertFalse(lines.contains("ada@example.com"))
        XCTAssertFalse(lines.contains("Button stuck"))

        sender.updateDraft("Still stuck")
        transport.result = .failure(.unavailable)
        let failed = await sender.submit()
        assertSubmit(failed, equals: .failure(.unavailable))
        XCTAssertEqual(sender.draft, "Still stuck")
        XCTAssertEqual(store.draft, "Still stuck")
        XCTAssertEqual(sender.status, .failed(.unavailable))
    }

    func testNotConfiguredAndEmptyDoNotCrashOrDropTheDraft() async {
        let transport = FakeTransport()
        transport.result = .failure(.notConfigured)
        let store = MemoryFeedbackStore(draft: "Hello there")
        let sender = makeSender(transport: transport, store: store)
        let result = await sender.submit()
        assertSubmit(result, equals: .failure(.notConfigured))
        XCTAssertEqual(sender.draft, "Hello there")
        XCTAssertEqual(sender.status, .failed(.notConfigured))

        sender.updateDraft("   ")
        let empty = await sender.submit()
        assertSubmit(empty, equals: .failure(.emptyMessage))
        XCTAssertEqual(sender.draft, "   ")
    }

    func testClientRateLimitKeepsTheDraft() async {
        let transport = FakeTransport()
        let now = Date(timeIntervalSince1970: 1_000)
        let store = MemoryFeedbackStore(draft: "Again", submissionDates: [now.addingTimeInterval(-5)])
        let sender = makeSender(
            transport: transport,
            store: store,
            rateLimit: FeedbackRateLimit(minimumInterval: 30, maximumPerWindow: 8, window: 100),
            now: { now }
        )
        let result = await sender.submit()
        if case .failure(.rateLimited(let until)) = result {
            XCTAssertEqual(until, now.addingTimeInterval(-5).addingTimeInterval(30))
        } else {
            XCTFail("expected rate limit")
        }
        XCTAssertEqual(sender.draft, "Again")
        XCTAssertTrue(transport.payloads.isEmpty)
    }

    func testChannelDetection() {
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: "sandboxReceipt", isDebug: false), .testflight)
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: "receipt", isDebug: true), .testflight)
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: "receipt", isDebug: false), .production)
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: nil, isDebug: false), .production)
    }

    func testCallableWithoutFirebaseIsNotConfigured() async {
        let payload = FeedbackPayload(
            report: FeedbackReport(
                message: "Hi",
                logs: [],
                device: FeedbackDeviceInfo(
                    appID: "test.app",
                    version: "1",
                    build: "1",
                    systemVersion: "17",
                    deviceModel: "iPhone",
                    channel: .production
                )
            ),
            rateLimitKey: "rate-key-abc12345"
        )
        let transport = CallableFeedbackTransport()
        do {
            try await transport.submit(payload)
            XCTFail("expected not configured")
        } catch let error as FeedbackError {
            XCTAssertEqual(error, .notConfigured)
        } catch {
            XCTFail("unexpected error")
        }
    }

    func testPlainStatusAndFormCanBeBuilt() {
        XCTAssertEqual(FeedbackFormStatus.plainText(.failed(.unavailable)), "Not sent. Try again.")
        let sender = makeSender(store: MemoryFeedbackStore(draft: "Kept"))
        _ = FeedbackFormView(sender: sender, title: "Send", messagePrompt: "Note", sendTitle: "Submit")
        XCTAssertEqual(sender.draft, "Kept")
    }

    func testGatePrefersTheDailyCapAndReportsCooldown() {
        let now = Date(timeIntervalSince1970: 5_000)
        let limit = FeedbackRateLimit(minimumInterval: 30, maximumPerWindow: 8, window: 100)
        XCTAssertNil(FeedbackRateLimitGate.current(limit: limit, submissions: [now.addingTimeInterval(-30)], now: now))
        let cooldown = FeedbackRateLimitGate.current(limit: limit, submissions: [now.addingTimeInterval(-5)], now: now)
        XCTAssertEqual(cooldown?.kind, .cooldown)
        XCTAssertEqual(cooldown?.until, now.addingTimeInterval(25))
        let dates = (0..<8).map { now.addingTimeInterval(TimeInterval(-90 + $0 * 10)) }
        let cap = FeedbackRateLimitGate.current(limit: limit, submissions: dates, now: now)
        XCTAssertEqual(cap?.kind, .dailyCap)
    }

    func testRefreshClearsACooldownAndReturnsSend() async {
        let start = Date(timeIntervalSince1970: 2_000)
        var current = start
        let transport = FakeTransport()
        let store = MemoryFeedbackStore(draft: "Hello")
        let sender = makeSender(
            transport: transport,
            store: store,
            rateLimit: FeedbackRateLimit(minimumInterval: 30, maximumPerWindow: 8, window: 100),
            now: { current }
        )
        XCTAssertNil(sender.rateLimitStatus)
        let result = await sender.submit()
        assertSubmit(result, equals: .success(()))
        XCTAssertEqual(sender.status, .sent)
        XCTAssertEqual(sender.rateLimitStatus?.kind, .cooldown)
        current = start.addingTimeInterval(30)
        sender.refreshRateLimit(now: current)
        XCTAssertNil(sender.rateLimitStatus)
        XCTAssertEqual(sender.status, .idle)
        XCTAssertTrue(FeedbackFormView.sendIsEnabled(sender.status, confirmation: .standard, rateLimited: sender.rateLimitStatus != nil))
    }

    func testBeginSubmitKeepsTheSendOnTheSender() async {
        let transport = FakeTransport()
        let sender = makeSender(transport: transport, store: MemoryFeedbackStore(draft: "Hello"))
        let result = await sender.beginSubmit().value
        assertSubmit(result, equals: .success(()))
        XCTAssertEqual(sender.status, .sent)
        XCTAssertEqual(transport.payloads.count, 1)
    }

    private func makeLog() -> Log {
        Log(subsystem: "test.feedback", minimumLevel: .info, now: { Date(timeIntervalSince1970: 10) })
    }

    private func makeSender(
        log: Log? = nil,
        transport: FakeTransport = FakeTransport(),
        store: MemoryFeedbackStore = MemoryFeedbackStore(),
        rateLimit: FeedbackRateLimit = FeedbackRateLimit(minimumInterval: 0, maximumPerWindow: 10, window: 100),
        now: @escaping () -> Date = { Date(timeIntervalSince1970: 50) }
    ) -> FeedbackSender {
        let logger = log ?? makeLog()
        return FeedbackSender(
            log: logger,
            transport: transport,
            store: store,
            device: FeedbackDeviceInfo(
                appID: "test.app",
                version: "1.2",
                build: "9",
                systemVersion: "Version 17.0",
                deviceModel: "iPhone17,2",
                channel: .testflight
            ),
            rateLimit: rateLimit,
            now: now
        )
    }
}

private func assertSubmit(
    _ result: Result<Void, FeedbackError>,
    equals expected: Result<Void, FeedbackError>,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    switch (result, expected) {
    case (.success, .success):
        return
    case (.failure(let actual), .failure(let wanted)):
        XCTAssertEqual(actual, wanted, file: file, line: line)
    case (.success, .failure(let wanted)):
        XCTFail("expected \(wanted)", file: file, line: line)
    case (.failure(let actual), .success):
        XCTFail("expected success, got \(actual)", file: file, line: line)
    }
}

@MainActor
private final class FakeTransport: FeedbackTransport {
    var result: Result<Void, FeedbackError> = .success(())
    var payloads: [FeedbackPayload] = []

    func submit(_ payload: FeedbackPayload) async throws {
        payloads.append(payload)
        try result.get()
    }
}
