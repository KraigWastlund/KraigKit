import DeviceCheck
import FirebaseFunctions
import KraigLogging
import SwiftUI
import XCTest
@testable import KraigFeedback

@MainActor
final class FeedbackFailureTests: XCTestCase {
    func testLimitedUseAppCheckTokensAreRequired() {
        XCTAssertTrue(CallableFeedbackTransport.limitedUseOptions().requireLimitedUseAppCheckTokens)
    }

    func testUnconfiguredTransportDoesNotCall() async {
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { false },
            call: { _ in
                XCTFail("the callable must not run before Firebase is configured")
            }
        )
        let payload = samplePayload()
        do {
            try await transport.submit(payload)
            XCTFail("expected not configured")
        } catch let error as FeedbackError {
            XCTAssertEqual(error, .notConfigured)
        } catch {
            XCTFail("unexpected error")
        }
    }

    func testSenderSurfacesAppCheckAndHidesTokens() async {
        let secret = "eyJhbGciOiJIUzI1NiJ9.payloadvalue.signaturevalue"
        var recorded: (FeedbackError, FeedbackFailureDetail?)?
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            call: { _ in
                throw NSError(
                    domain: FeedbackFailureDetail.functionsDomain,
                    code: FunctionsErrorCode.unauthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: "Unauthenticated \(secret)"]
                )
            }
        )
        let store = MemoryFeedbackStore(draft: "Button stuck")
        let log = Log(subsystem: "test.feedback.failure", minimumLevel: .info)
        let sender = makeSender(log: log, transport: transport, store: store)
        sender.onFailure = { @MainActor (error: FeedbackError, detail: FeedbackFailureDetail?) in
            recorded = (error, detail)
        }
        let result = await sender.submit()
        guard case .failure(let error) = result else {
            XCTFail("expected app check")
            return
        }
        XCTAssertEqual(error, .appCheck)
        XCTAssertEqual(sender.status, .failed(.appCheck))
        XCTAssertEqual(sender.draft, "Button stuck")
        XCTAssertEqual(recorded?.0, .appCheck)
        let detail = sender.failureDetail
        XCTAssertEqual(detail?.error.domain, FeedbackFailureDetail.functionsDomain)
        XCTAssertEqual(detail?.error.code, FunctionsErrorCode.unauthenticated.rawValue)
        XCTAssertEqual(detail?.codeLine.contains(secret), false)
        XCTAssertEqual(detail?.localizedCodeLine.contains(secret), false)
        XCTAssertTrue(detail?.localizedCodeLine.hasPrefix("Error code:") ?? false)
        let lines = log.recentEntries.map(\.message).joined(separator: " ")
        XCTAssertFalse(lines.contains(secret))
        XCTAssertTrue(lines.contains("app-check"))
        XCTAssertFalse(lines.contains("Button stuck"))
    }

    func testClassificationKeepsTheCasesDistinct() {
        let now = Date(timeIntervalSince1970: 5_000)
        let appCheck = FeedbackFailureDetail.classify(
            NSError(
                domain: FeedbackFailureDetail.functionsDomain,
                code: FunctionsErrorCode.failedPrecondition.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "app-check"]
            ),
            now: now
        )
        XCTAssertEqual(appCheck.error, .appCheck)

        let misconfigured = FeedbackFailureDetail.classify(
            NSError(
                domain: FeedbackFailureDetail.functionsDomain,
                code: FunctionsErrorCode.failedPrecondition.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "misconfigured"]
            ),
            now: now
        )
        XCTAssertEqual(misconfigured.error, .rejected)

        let invalid = FeedbackFailureDetail.classify(
            NSError(domain: FeedbackFailureDetail.functionsDomain, code: FunctionsErrorCode.invalidArgument.rawValue),
            now: now
        )
        XCTAssertEqual(invalid.error, .invalid)

        let limited = FeedbackFailureDetail.classify(
            NSError(domain: FeedbackFailureDetail.functionsDomain, code: FunctionsErrorCode.resourceExhausted.rawValue),
            now: now
        )
        XCTAssertEqual(limited.error, .rateLimited(until: now.addingTimeInterval(60)))

        let offline = FeedbackFailureDetail.classify(
            NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet),
            now: now
        )
        XCTAssertEqual(offline.error, .unavailable)

        let other = FeedbackFailureDetail.classify(
            NSError(domain: FeedbackFailureDetail.functionsDomain, code: FunctionsErrorCode.permissionDenied.rawValue),
            now: now
        )
        XCTAssertEqual(other.error, .rejected)
    }

    func testDeviceCheckAndAppCheckCodesAreKeptAndSecretsAreNot() {
        let keyID = "abcdef0123456789abcdef0123456789"
        let deviceCheck = NSError(domain: FeedbackFailureDetail.deviceCheckDomain, code: DCError.serverUnavailable.rawValue)
        let error = NSError(
            domain: FeedbackFailureDetail.appCheckDomain,
            code: 0,
            userInfo: [
                NSUnderlyingErrorKey: deviceCheck,
                NSLocalizedFailureReasonErrorKey: "App Attest key id \(keyID) HTTP status code: 403",
            ]
        )
        let classified = FeedbackFailureDetail.classify(error)
        XCTAssertEqual(classified.error, .appCheck)
        XCTAssertEqual(classified.detail.appCheckCode, 0)
        XCTAssertEqual(classified.detail.deviceCheckCode, DCError.serverUnavailable.rawValue)
        XCTAssertEqual(classified.detail.httpStatus, 403)
        XCTAssertTrue(classified.detail.codeLine.contains("appcheck unknown"))
        XCTAssertTrue(classified.detail.codeLine.contains("dc server-unavailable"))
        XCTAssertTrue(classified.detail.codeLine.contains("http 403"))
        XCTAssertFalse(classified.detail.codeLine.contains(keyID))
        XCTAssertFalse(classified.detail.localizedCodeLine.contains(keyID))
        XCTAssertTrue(FeedbackFormView.showsErrorCode(.failed(.appCheck)))
        XCTAssertFalse(FeedbackFormView.showsErrorCode(.sent))
        XCTAssertNil(FeedbackFormStyle.system.tint)
        XCTAssertNil(FeedbackFormStyle.system.background)
        XCTAssertNil(FeedbackFormStyle.system.foreground)
        XCTAssertNil(FeedbackFormStyle.system.secondary)
        XCTAssertNil(FeedbackFormStyle.system.sendFont)
        XCTAssertNil(FeedbackFormStyle.system.messageBackground)
        XCTAssertNil(FeedbackFormStyle.system.footnote)
        XCTAssertEqual(FeedbackFormStyle(messageMinimumHeight: 120), FeedbackFormStyle.system)
        XCTAssertNotEqual(FeedbackFormStyle(messageMinimumHeight: 96), FeedbackFormStyle.system)
        XCTAssertEqual(FeedbackFormLayout.horizontalPadding, 24)
        XCTAssertEqual(FeedbackFormLayout.verticalPadding, 16)
        XCTAssertEqual(FeedbackFormLayout.spacing, 12)
        XCTAssertEqual(FeedbackFormLayout.messageFloor, 96)
        XCTAssertNil(FeedbackFormStyle.system.messageBorderColor)
        XCTAssertEqual(FeedbackFormStyle.system.messageBorderWidth, 1)
        XCTAssertNil(FeedbackFormStyle.system.screenshotButtonTint)
        let screenshotTint = FeedbackFormStyle(tint: .blue, screenshotButtonTint: .orange)
        XCTAssertEqual(screenshotTint.tint, .blue)
        XCTAssertEqual(screenshotTint.screenshotButtonTint, .orange)
        XCTAssertNotEqual(screenshotTint, FeedbackFormStyle(tint: .blue))
        XCTAssertEqual(FeedbackAccessibility.messageIdentifier, "kraigkit.feedback.message")
        XCTAssertEqual(FeedbackAccessibility.sendIdentifier, "kraigkit.feedback.send")
    }

    func testSimulatedAppCheckFailureDoesNotCall() async {
        var calls = 0
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            simulateAppCheckFailure: true,
            call: { _ in calls += 1 }
        )
        do {
            try await transport.submit(samplePayload())
            XCTFail("expected app check")
        } catch let failure as FeedbackCallFailure {
            XCTAssertEqual(failure.error, .appCheck)
            XCTAssertEqual(failure.detail.error.domain, FeedbackFailureDetail.appCheckDomain)
            XCTAssertEqual(failure.detail.httpStatus, 403)
            XCTAssertTrue(failure.detail.codeLine.contains("http 403"))
            XCTAssertEqual(failure.detail, CallableFeedbackTransport.simulatedAppCheckFailure().detail)
        } catch {
            XCTFail("unexpected error")
        }
        XCTAssertEqual(calls, 0)
    }

    func testSimulatedAppCheckFailureIgnoresMissingFirebase() async {
        var calls = 0
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { false },
            simulateAppCheckFailure: true,
            call: { _ in calls += 1 }
        )
        do {
            try await transport.submit(samplePayload())
            XCTFail("expected app check")
        } catch let failure as FeedbackCallFailure {
            XCTAssertEqual(failure.error, .appCheck)
            XCTAssertEqual(failure.detail.httpStatus, 403)
            XCTAssertTrue(failure.detail.codeLine.contains("http 403"))
        } catch let error as FeedbackError {
            XCTFail("expected app check, got \(error)")
        } catch {
            XCTFail("unexpected error")
        }
        XCTAssertEqual(calls, 0)
    }

    func testDefaultSendFetchesAppCheckOnce() async {
        XCTAssertTrue(CallableFeedbackTransport.attachesSDKLimitedUseToken(hasInjectedToken: false))
        XCTAssertTrue(CallableFeedbackTransport.attachesSDKLimitedUseToken(hasInjectedToken: true))
        XCTAssertTrue(CallableFeedbackTransport.limitedUseOptions().requireLimitedUseAppCheckTokens)
        var sdkCalls = 0
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            call: { _ in sdkCalls += 1 }
        )
        try? await transport.submit(samplePayload())
        XCTAssertEqual(sdkCalls, 1)
    }

    func testInjectedTokenIsNotFetchedAndTheSDKFetchStaysRequired() async {
        let payload = samplePayload()
        var manualFetches = 0
        var calls = 0
        let transport = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            limitedUseToken: {
                manualFetches += 1
                return "limited-use-token-value"
            },
            call: { _ in calls += 1 }
        )
        try? await transport.submit(payload)
        XCTAssertEqual(manualFetches, 0)
        XCTAssertEqual(calls, 1)

        var called = false
        let throwingSource = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            limitedUseToken: {
                manualFetches += 1
                throw NSError(domain: FeedbackFailureDetail.appCheckDomain, code: 1)
            },
            call: { _ in called = true }
        )
        try? await throwingSource.submit(payload)
        XCTAssertEqual(manualFetches, 0)
        XCTAssertTrue(called)
    }

    func testSDKAppCheckErrorIsAppCheckWithoutAManualFetch() async {
        let sdkOnly = CallableFeedbackTransport(
            functionName: "feedbackToGithub",
            isConfigured: { true },
            call: { _ in
                throw NSError(domain: FeedbackFailureDetail.appCheckDomain, code: 4)
            }
        )
        do {
            try await sdkOnly.submit(samplePayload())
            XCTFail("expected app check")
        } catch let failure as FeedbackCallFailure {
            XCTAssertEqual(failure.error, .appCheck)
            XCTAssertEqual(failure.detail.appCheckCode, 4)
        } catch {
            XCTFail("unexpected error")
        }
    }

    private func samplePayload() -> FeedbackPayload {
        FeedbackPayload(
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
    }

    private func makeSender(log: Log, transport: CallableFeedbackTransport, store: MemoryFeedbackStore) -> FeedbackSender {
        FeedbackSender(
            log: log,
            transport: transport,
            store: store,
            device: FeedbackDeviceInfo(
                appID: "test.app",
                version: "1",
                build: "1",
                systemVersion: "17",
                deviceModel: "iPhone",
                channel: .production
            ),
            rateLimit: FeedbackRateLimit(minimumInterval: 0, maximumPerWindow: 10, window: 100)
        )
    }
}
