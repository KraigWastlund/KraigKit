import Foundation
import KraigLogging

public enum FeedbackChannel: String, Sendable, Equatable, Codable {
    case testflight
    case production
}

public enum FeedbackError: Error, Equatable, Sendable {
    case emptyMessage
    case rateLimited(until: Date)
    case notConfigured
    /// The network failed, or the function could not be reached.
    case unavailable
    /// App Check or DeviceCheck rejected the send. A token fetch failure, a `DCError`, a Functions
    /// `unauthenticated` response, or `failed-precondition` whose message is App Check.
    case appCheck
    /// The function rejected the payload (`invalid-argument`).
    case invalid
    /// The function refused the send for another reason, such as permission or a missing server setting.
    case rejected
}

public struct FeedbackLogLine: Sendable, Equatable, Codable {
    public var timestamp: Date
    public var level: String
    public var category: String
    public var message: String
    public var source: String

    public init(timestamp: Date, level: String, category: String, message: String, source: String) {
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.message = message
        self.source = source
    }
}

public struct FeedbackDeviceInfo: Sendable, Equatable, Codable {
    public var appID: String
    public var version: String
    public var build: String
    public var systemVersion: String
    public var deviceModel: String
    public var channel: FeedbackChannel

    public init(
        appID: String,
        version: String,
        build: String,
        systemVersion: String,
        deviceModel: String,
        channel: FeedbackChannel
    ) {
        self.appID = appID
        self.version = version
        self.build = build
        self.systemVersion = systemVersion
        self.deviceModel = deviceModel
        self.channel = channel
    }
}

public struct FeedbackReport: Sendable, Equatable, Codable {
    public var message: String
    public var logs: [FeedbackLogLine]
    public var device: FeedbackDeviceInfo
    /// One JPEG, already re-encoded. Nil when the report has no screenshot.
    public var screenshotJPEG: Data?

    public init(message: String, logs: [FeedbackLogLine], device: FeedbackDeviceInfo, screenshotJPEG: Data? = nil) {
        self.message = message
        self.logs = logs
        self.device = device
        self.screenshotJPEG = screenshotJPEG
    }
}

/// Sent to the callable. `rateLimitKey` is a random id for server rate limiting.
/// The Cloud Function must not copy it into the GitHub issue.
public struct FeedbackPayload: Sendable, Equatable, Codable {
    public var report: FeedbackReport
    public var rateLimitKey: String

    public init(report: FeedbackReport, rateLimitKey: String) {
        self.report = report
        self.rateLimitKey = rateLimitKey
    }

    public var wire: [String: Any] {
        var result: [String: Any] = [
            "message": report.message,
            "logs": report.logs.map { line in
                [
                    "timestamp": FeedbackMessage.timestampString(line.timestamp),
                    "level": line.level,
                    "category": line.category,
                    "message": line.message,
                    "source": line.source,
                ]
            },
            "appID": report.device.appID,
            "version": report.device.version,
            "build": report.device.build,
            "systemVersion": report.device.systemVersion,
            "deviceModel": report.device.deviceModel,
            "channel": report.device.channel.rawValue,
            "rateLimitKey": rateLimitKey,
        ]
        if let screenshot = report.screenshotJPEG, !screenshot.isEmpty {
            result["screenshot"] = screenshot.base64EncodedString()
        }
        return result
    }
}

public enum FeedbackChannelDetector {
    /// Sandbox receipts are TestFlight. Debug builds are reported as TestFlight so they do not open production issues.
    /// Anything else is production. The app can pass its own channel instead of calling this.
    public static func channel(receiptLastPathComponent: String?, isDebug: Bool) -> FeedbackChannel {
        if receiptLastPathComponent == "sandboxReceipt" { return .testflight }
        if isDebug { return .testflight }
        return .production
    }
}

public enum FeedbackContext {
    public static var isDebug: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// Hardware identifier such as `iPhone17,2`. This is not `UIDevice.name`, which can be a person's name.
    public static func deviceModel() -> String {
        var system = utsname()
        guard uname(&system) == 0 else { return "unknown" }
        let machine = system.machine
        let value = withUnsafeBytes(of: machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return value.isEmpty ? "unknown" : value
    }

    public static func deviceInfo(
        bundle: Bundle = .main,
        systemVersion: String = ProcessInfo.processInfo.operatingSystemVersionString,
        deviceModel: String = FeedbackContext.deviceModel(),
        channel: FeedbackChannel? = nil,
        receiptLastPathComponent: String? = bundleReceiptLastComponent(),
        isDebug: Bool = FeedbackContext.isDebug
    ) -> FeedbackDeviceInfo {
        let resolved = channel ?? FeedbackChannelDetector.channel(
            receiptLastPathComponent: receiptLastPathComponent,
            isDebug: isDebug
        )
        return FeedbackDeviceInfo(
            appID: bundle.bundleIdentifier ?? "",
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            systemVersion: systemVersion,
            deviceModel: deviceModel,
            channel: resolved
        )
    }

    public static func bundleReceiptLastComponent(bundle: Bundle = .main) -> String? {
        bundle.appStoreReceiptURL?.lastPathComponent
    }
}

public enum FeedbackMessage {
    public static let maximumLength = 5_000
    public static let maximumLogLines = 200

    /// A fresh formatter each call. `ISO8601DateFormatter` is not `Sendable`, so it is not stored.
    static func timestampString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// Trims, caps the length, and strips emails and key-like secrets from each line.
    /// Newlines stay so the first line can be an issue title. Empty text returns nil.
    public static func prepare(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lines = trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { piece in
            LogRedactor.redact(String(piece))
        }
        var text = lines.joined(separator: "\n")
        if text.count > maximumLength {
            text = String(text.prefix(maximumLength))
        }
        let collapsed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? nil : collapsed
    }

    public static func lines(from log: Log, limit: Int = maximumLogLines) -> [FeedbackLogLine] {
        let capped = max(0, limit)
        return log.recentEntries.suffix(capped).map { entry in
            FeedbackLogLine(
                timestamp: entry.timestamp,
                level: String(describing: entry.level),
                category: entry.category,
                message: entry.message,
                source: "\(entry.fileID):\(entry.line)"
            )
        }
    }
}

public struct FeedbackRateLimit: Sendable, Equatable {
    public var minimumInterval: TimeInterval
    public var maximumPerWindow: Int
    public var window: TimeInterval

    public init(minimumInterval: TimeInterval = 30, maximumPerWindow: Int = 8, window: TimeInterval = 60 * 60 * 24) {
        self.minimumInterval = minimumInterval
        self.maximumPerWindow = maximumPerWindow
        self.window = window
    }
}

/// Why a send is held back, and until when. The daily cap wins when both would apply.
public enum FeedbackRateLimitKind: Equatable, Sendable {
    /// The minimum interval after the last send has not elapsed.
    case cooldown
    /// The maximum number of sends in the window has been reached.
    case dailyCap
}

public struct FeedbackRateLimitGate: Equatable, Sendable {
    public var kind: FeedbackRateLimitKind
    public var until: Date

    public init(kind: FeedbackRateLimitKind, until: Date) {
        self.kind = kind
        self.until = until
    }

    public func secondsRemaining(at now: Date) -> Int {
        max(0, Int(until.timeIntervalSince(now).rounded(.up)))
    }

    public static func current(limit: FeedbackRateLimit, submissions: [Date], now: Date) -> FeedbackRateLimitGate? {
        let window = max(0, limit.window)
        let recent = submissions.filter { now.timeIntervalSince($0) <= window }.sorted()
        let maximum = max(1, limit.maximumPerWindow)
        if recent.count >= maximum, let oldest = recent.first {
            return FeedbackRateLimitGate(kind: .dailyCap, until: oldest.addingTimeInterval(window))
        }
        let interval = max(0, limit.minimumInterval)
        if let last = recent.last, now.timeIntervalSince(last) < interval {
            return FeedbackRateLimitGate(kind: .cooldown, until: last.addingTimeInterval(interval))
        }
        return nil
    }

    /// Kit defaults; the app catalog wins when it defines the same key.
    public static func explanation(_ gate: FeedbackRateLimitGate, now: Date) -> String {
        switch gate.kind {
        case .cooldown:
            let seconds = max(1, gate.secondsRemaining(at: now))
            return FeedbackLocalization.format(
                "Please wait %@ seconds before sending more feedback.",
                default: "Please wait %@ seconds before sending more feedback.",
                comment: "Shown under Feedback sent during the short cooldown. %@ is the whole seconds remaining.",
                String(seconds)
            )
        case .dailyCap:
            return FeedbackLocalization.string(
                "You've reached today's feedback limit. You can send more tomorrow.",
                default: "You've reached today's feedback limit. You can send more tomorrow.",
                comment: "Shown under Feedback sent when the daily send cap has been reached."
            )
        }
    }
}
