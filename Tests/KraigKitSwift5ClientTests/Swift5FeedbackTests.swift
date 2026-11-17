import KraigFeedback
import KraigLogging
import XCTest

@MainActor
final class Swift5FeedbackTests: XCTestCase {
    func testFeedbackFromSwift5() async {
        let prepared = FeedbackMessage.prepare("Line one\nperson@example.com")
        XCTAssertEqual(prepared, "Line one\n<redacted-email>")
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: "sandboxReceipt", isDebug: false), .testflight)
        XCTAssertEqual(FeedbackChannelDetector.channel(receiptLastPathComponent: nil, isDebug: false), .production)

        let log = Log(subsystem: "client.test", minimumLevel: .info)
        log.warning("saved", category: "persistence")
        let transport = Swift5FeedbackTransport()
        let store = MemoryFeedbackStore(draft: "Need help", rateLimitKey: "rate-key-swift5")
        let sender = FeedbackSender(
            log: log,
            transport: transport,
            store: store,
            device: FeedbackDeviceInfo(
                appID: "test.client",
                version: "2",
                build: "3",
                systemVersion: "17.0",
                deviceModel: "iPhone",
                channel: .production
            ),
            rateLimit: FeedbackRateLimit(minimumInterval: 0, maximumPerWindow: 5, window: 60)
        )
        let sent = await sender.submit()
        XCTAssertEqual(sent, .success(()))
        XCTAssertEqual(sender.draft, "")
        XCTAssertEqual(transport.payloads.first?.report.logs.first?.message, "saved")
        XCTAssertEqual(transport.payloads.first?.report.device.channel, .production)
        XCTAssertEqual(transport.payloads.first?.rateLimitKey, "rate-key-swift5")

        sender.updateDraft("Still here")
        transport.error = .unavailable
        let failed = await sender.submit()
        XCTAssertEqual(failed, .failure(.unavailable))
        XCTAssertEqual(sender.draft, "Still here")
        XCTAssertEqual(FeedbackFormStatus.plainText(.failed(.unavailable)), "Not sent. Try again.")
        _ = FeedbackFormView(sender: sender)
    }
}

@MainActor
private final class Swift5FeedbackTransport: FeedbackTransport {
    var payloads: [FeedbackPayload] = []
    var error: FeedbackError?

    func submit(_ payload: FeedbackPayload) async throws {
        payloads.append(payload)
        if let error { throw error }
    }
}
