import Combine
import Foundation
import KraigLogging

public enum FeedbackFormStatus: Equatable, Sendable {
    case idle
    case sending
    case sent
    case failed(FeedbackError)

    public static func plainText(_ status: FeedbackFormStatus) -> String {
        switch status {
        case .idle:
            ""
        case .sending:
            "Sending"
        case .sent:
            "Sent"
        case .failed(.emptyMessage):
            "Write a message first"
        case .failed(.rateLimited):
            "Try again later"
        case .failed(.notConfigured), .failed(.unavailable):
            "Not sent. Try again."
        case .failed(.appCheck), .failed(.invalid), .failed(.rejected):
            "Not sent"
        }
    }
}

/// Builds a feedback report from the typed draft and the redacted log buffer, then sends it.
/// A failed send keeps the draft. Nothing in the log line is the message text.
@MainActor
public final class FeedbackSender: ObservableObject {
    @Published public private(set) var draft: String
    /// One optional screenshot. The form picker and the app both set this. A new value replaces the previous one.
    @Published public private(set) var screenshot: Data?
    @Published public private(set) var status: FeedbackFormStatus
    /// Domains and codes from the last transport failure. Nil after a success, an empty message, or the client rate limit.
    /// Safe to log: it has no message text and no token.
    @Published public private(set) var failureDetail: FeedbackFailureDetail?

    /// Called on the main actor when a send fails. `detail` is set for a transport failure and nil for an empty message or the client rate limit.
    public var onFailure: (@MainActor (FeedbackError, FeedbackFailureDetail?) -> Void)?

    private let log: Log
    private let transport: any FeedbackTransport
    private let store: any FeedbackStateStoring
    private let device: FeedbackDeviceInfo
    private let rateLimit: FeedbackRateLimit
    private let now: () -> Date
    private let logLines: () -> [FeedbackLogLine]

    public init(
        log: Log,
        transport: any FeedbackTransport,
        store: any FeedbackStateStoring,
        device: FeedbackDeviceInfo,
        rateLimit: FeedbackRateLimit = FeedbackRateLimit(),
        now: @escaping () -> Date = { Date() },
        logLines: (() -> [FeedbackLogLine])? = nil
    ) {
        self.log = log
        self.transport = transport
        self.store = store
        self.device = device
        self.rateLimit = rateLimit
        self.now = now
        self.draft = store.draft
        self.status = .idle
        if let logLines {
            self.logLines = logLines
        } else {
            self.logLines = { FeedbackMessage.lines(from: log) }
        }
    }

    public func updateDraft(_ text: String) {
        draft = text
        store.draft = text
    }

    /// Stores one image for the next send. Pass nil to remove it. The bytes are not written to UserDefaults.
    public func attachScreenshot(_ data: Data?) {
        screenshot = data
    }

    /// Sends the current draft. On failure the draft is still here and ``status`` explains why.
    @discardableResult
    public func submit() async -> Result<Void, FeedbackError> {
        failureDetail = nil
        status = .sending
        guard let message = FeedbackMessage.prepare(draft) else {
            return recordFailure(.emptyMessage, detail: nil)
        }
        if let until = nextAllowedDate() {
            return recordFailure(.rateLimited(until: until), detail: nil)
        }
        let report = FeedbackReport(
            message: message,
            logs: logLines(),
            device: device,
            screenshotJPEG: screenshot.flatMap { FeedbackScreenshotEncoder.jpeg(from: $0) }
        )
        let payload = FeedbackPayload(report: report, rateLimitKey: store.rateLimitKey)
        do {
            try await transport.submit(payload)
        } catch let failure as FeedbackCallFailure {
            return recordFailure(failure.error, detail: failure.detail)
        } catch let error as FeedbackError {
            return recordFailure(error, detail: nil)
        } catch {
            let classified = FeedbackFailureDetail.classify(error)
            return recordFailure(classified.error, detail: classified.detail)
        }
        recordSubmission()
        draft = ""
        store.draft = ""
        screenshot = nil
        status = .sent
        log.info("feedback submit sent channel \(device.channel.rawValue, privacy: .public)", category: "feedback")
        return .success(())
    }

    private func nextAllowedDate() -> Date? {
        let moment = now()
        let window = max(0, rateLimit.window)
        let recent = store.submissionDates.filter { moment.timeIntervalSince($0) <= window }.sorted()
        let interval = max(0, rateLimit.minimumInterval)
        if let last = recent.last, moment.timeIntervalSince(last) < interval {
            return last.addingTimeInterval(interval)
        }
        let maximum = max(1, rateLimit.maximumPerWindow)
        if recent.count >= maximum, let oldest = recent.first {
            return oldest.addingTimeInterval(window)
        }
        return nil
    }

    private func recordSubmission() {
        let moment = now()
        let window = max(0, rateLimit.window)
        var dates = store.submissionDates.filter { moment.timeIntervalSince($0) <= window }
        dates.append(moment)
        store.submissionDates = dates
    }

    private func recordFailure(_ error: FeedbackError, detail: FeedbackFailureDetail?) -> Result<Void, FeedbackError> {
        failureDetail = detail
        status = .failed(error)
        if let code = detail?.codeLine, !code.isEmpty {
            log.info(
                "feedback submit failed \(Self.word(for: error), privacy: .public) \(code, privacy: .public)",
                category: "feedback"
            )
        } else {
            log.info("feedback submit failed \(Self.word(for: error), privacy: .public)", category: "feedback")
        }
        onFailure?(error, detail)
        return .failure(error)
    }

    private static func word(for error: FeedbackError) -> String {
        switch error {
        case .emptyMessage: "empty"
        case .rateLimited: "rate-limited"
        case .notConfigured: "not-configured"
        case .unavailable: "unavailable"
        case .appCheck: "app-check"
        case .invalid: "invalid"
        case .rejected: "rejected"
        }
    }
}
