import KraigFeedback
import KraigLogging
import SwiftUI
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
        assertSubmit(sent, equals: .success(()))
        XCTAssertEqual(sender.draft, "")
        XCTAssertEqual(transport.payloads.first?.report.logs.first?.message, "saved")
        XCTAssertEqual(transport.payloads.first?.report.device.channel, .production)
        XCTAssertEqual(transport.payloads.first?.rateLimitKey, "rate-key-swift5")

        sender.updateDraft("Still here")
        transport.error = .unavailable
        let failed = await sender.submit()
        assertSubmit(failed, equals: .failure(.unavailable))
        XCTAssertEqual(sender.draft, "Still here")
        XCTAssertEqual(FeedbackFormStatus.plainText(.failed(.unavailable)), "Not sent. Try again.")
        XCTAssertEqual(FeedbackFormStatus.plainText(.failed(.appCheck)), "Not sent")
        XCTAssertEqual(FeedbackFormStatus.plainText(.failed(.invalid)), "Not sent")
        XCTAssertNil(FeedbackFormStyle.system.tint)
        XCTAssertNil(FeedbackFormStyle.system.screenshotButtonTint)
        XCTAssertEqual(FeedbackFormStyle(screenshotButtonTint: Color.orange).screenshotButtonTint, Color.orange)
        XCTAssertEqual(FeedbackAccessibility.messageIdentifier, "kraigkit.feedback.message")
        XCTAssertEqual(FeedbackAccessibility.sendIdentifier, "kraigkit.feedback.send")
        XCTAssertEqual(FeedbackFormStyle(footnote: "Kept locally", messageMinimumHeight: 96).footnote, "Kept locally")
        _ = CallableFeedbackTransport(simulateAppCheckFailure: false)
        XCTAssertEqual(FeedbackSentConfirmation.standard.message, "Thanks! Feedback sent.")
        XCTAssertGreaterThanOrEqual(FeedbackSentConfirmation.standard.duration, 1.5)
        XCTAssertLessThanOrEqual(FeedbackSentConfirmation.standard.duration, 2)
        _ = FeedbackFormView(sender: sender, onSent: {})
            .feedbackFormStyle(FeedbackFormStyle(tint: Color.accentColor, background: Color.clear))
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
private final class Swift5FeedbackTransport: FeedbackTransport {
    var payloads: [FeedbackPayload] = []
    var error: FeedbackError?

    func submit(_ payload: FeedbackPayload) async throws {
        payloads.append(payload)
        if let error { throw error }
    }
}
