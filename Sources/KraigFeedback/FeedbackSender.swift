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
        case .failed(.rejected):
            "Not sent"
        }
    }
}

/// Builds a feedback report from the typed draft and the redacted log buffer, then sends it.
/// A failed send keeps the draft. Nothing in the log line is the message text.
@MainActor
public final class FeedbackSender: ObservableObject {
    @Published public private(set) var draft: String
    @Published public private(set) var status: FeedbackFormStatus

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

    /// Sends the current draft. On failure the draft is still here and ``status`` explains why.
    @discardableResult
    public func submit() async -> Result<Void, FeedbackError> {
        status = .sending
        guard let message = FeedbackMessage.prepare(draft) else {
            status = .failed(.emptyMessage)
            log.info("feedback submit failed empty", category: "feedback")
            return .failure(.emptyMessage)
        }
        if let until = nextAllowedDate() {
            let error = FeedbackError.rateLimited(until: until)
            status = .failed(error)
            log.info("feedback submit failed rate-limited", category: "feedback")
            return .failure(error)
        }
        let report = FeedbackReport(message: message, logs: logLines(), device: device)
        let payload = FeedbackPayload(report: report, rateLimitKey: store.rateLimitKey)
        do {
            try await transport.submit(payload)
        } catch let error as FeedbackError {
            status = .failed(error)
            log.info("feedback submit failed \(Self.word(for: error), privacy: .public)", category: "feedback")
            return .failure(error)
        } catch {
            status = .failed(.unavailable)
            log.info("feedback submit failed unavailable", category: "feedback")
            return .failure(.unavailable)
        }
        recordSubmission()
        draft = ""
        store.draft = ""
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

    private static func word(for error: FeedbackError) -> String {
        switch error {
        case .emptyMessage: "empty"
        case .rateLimited: "rate-limited"
        case .notConfigured: "not-configured"
        case .unavailable: "unavailable"
        case .rejected: "rejected"
        }
    }
}
