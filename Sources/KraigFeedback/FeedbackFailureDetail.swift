import DeviceCheck
import Foundation
import FirebaseFunctions

/// Domains and codes from a failed send. Safe to log and to show on screen.
/// The message, the App Check token, and the error's description text are not stored.
public struct FeedbackFailureDetail: Equatable, Sendable {
    public struct Link: Equatable, Sendable {
        public var domain: String
        public var code: Int

        public init(domain: String, code: Int) {
            self.domain = domain
            self.code = code
        }
    }

    /// `AppCheckErrorDomain` (`com.firebase.appCheck`). Compared as a string so this type does not link FirebaseAppCheck.
    public static let appCheckDomain = "com.firebase.appCheck"
    /// `DCError.errorDomain`.
    public static let deviceCheckDomain = DCError.errorDomain
    /// `FunctionsErrorDomain`.
    public static let functionsDomain = FunctionsErrorDomain

    public static let maximumUnderlyingDepth = 4

    public var error: Link
    public var underlying: [Link]
    public var httpStatus: Int?
    public var appCheckCode: Int?
    public var deviceCheckCode: Int?

    public init(error: Link, underlying: [Link] = [], httpStatus: Int? = nil, appCheckCode: Int? = nil, deviceCheckCode: Int? = nil) {
        self.error = error
        self.underlying = underlying
        self.httpStatus = httpStatus
        self.appCheckCode = appCheckCode
        self.deviceCheckCode = deviceCheckCode
    }

    public init(_ error: Error) {
        let chain = Self.chain(startingAt: error as NSError)
        let links = chain.map { Link(domain: $0.domain, code: $0.code) }
        self.error = links[0]
        self.underlying = Array(links.dropFirst())
        self.httpStatus = chain.lazy.compactMap(Self.httpStatus(of:)).first
        self.appCheckCode = chain.first { $0.domain == Self.appCheckDomain }?.code
        self.deviceCheckCode = chain.first { $0.domain == Self.deviceCheckDomain }?.code
    }

    /// Domains and numbers only, for example `com.firebase.functions 16, http 401, dc server-unavailable`.
    public var codeLine: String {
        var parts = ["\(error.domain) \(error.code)"]
        parts += underlying.map { "under \($0.domain) \($0.code)" }
        if let httpStatus {
            parts.append("http \(httpStatus)")
        }
        if let appCheckCode {
            parts.append("appcheck \(Self.appCheckName(appCheckCode))")
        }
        if let deviceCheckCode {
            parts.append("dc \(Self.deviceCheckName(deviceCheckCode))")
        }
        return parts.joined(separator: ", ")
    }

    /// The small line under a failed send. The prefix is localized (`Error code: %@` in the app catalog, then the module catalog). ``codeLine`` is not translated.
    public var localizedCodeLine: String {
        FeedbackLocalization.format(
            "Error code: %@",
            default: "Error code: %@",
            comment: "Small line under a failed feedback send. %@ is error domains and numeric codes only, never the message or a token.",
            codeLine
        )
    }

    /// Maps a transport error onto a ``FeedbackError`` and keeps the diagnostic.
    ///
    /// App Check is its own case: an App Check or DeviceCheck error anywhere in the chain (a token
    /// fetch failure or `DCError`), a Functions `unauthenticated` response (this callable has no
    /// user sign-in, so that response is App Check refusing the request), or `failed-precondition`
    /// whose message is App Check (`app-check`). `resource-exhausted` is rate limited.
    /// `invalid-argument` is invalid. Network errors and Functions unavailable-style codes are
    /// unavailable. Anything else is rejected.
    public static func classify(_ error: Error, now: Date = Date()) -> (error: FeedbackError, detail: FeedbackFailureDetail) {
        let detail = FeedbackFailureDetail(error)
        if detail.appCheckCode != nil || detail.deviceCheckCode != nil {
            return (.appCheck, detail)
        }
        let nsError = error as NSError
        guard nsError.domain == functionsDomain else {
            return (.unavailable, detail)
        }
        switch FunctionsErrorCode(rawValue: nsError.code) {
        case .unauthenticated:
            return (.appCheck, detail)
        case .failedPrecondition where mentionsAppCheck(nsError):
            return (.appCheck, detail)
        case .invalidArgument:
            return (.invalid, detail)
        case .resourceExhausted:
            return (.rateLimited(until: now.addingTimeInterval(60)), detail)
        case .notFound, .unavailable, .deadlineExceeded, .unknown, .cancelled, .dataLoss, .unimplemented, .aborted, .`internal`, .OK:
            return (.unavailable, detail)
        case .failedPrecondition, .permissionDenied, .alreadyExists, .outOfRange:
            return (.rejected, detail)
        default:
            return (.rejected, detail)
        }
    }

    static func appCheckName(_ code: Int) -> String {
        switch code {
        case 1: "server-unreachable"
        case 2: "invalid-configuration"
        case 3: "keychain"
        case 4: "unsupported"
        default: "unknown"
        }
    }

    static func deviceCheckName(_ code: Int) -> String {
        if code == DCError.unknownSystemFailure.rawValue { return "unknown-system-failure" }
        if code == DCError.featureUnsupported.rawValue { return "feature-unsupported" }
        if code == DCError.invalidInput.rawValue { return "invalid-input" }
        if code == DCError.invalidKey.rawValue { return "invalid-key" }
        if code == DCError.serverUnavailable.rawValue { return "server-unavailable" }
        return "\(code)"
    }

    /// True when `text` names App Check. The text itself is not kept.
    private static func mentionsAppCheck(_ error: NSError) -> Bool {
        if containsAppCheckPhrase(error.localizedDescription) { return true }
        if let details = error.userInfo[FunctionsErrorDetailsKey] as? String {
            return containsAppCheckPhrase(details)
        }
        return false
    }

    private static func containsAppCheckPhrase(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("app-check") || lowered.contains("app check")
    }

    private static func chain(startingAt error: NSError) -> [NSError] {
        var chain = [error]
        while chain.count <= maximumUnderlyingDepth, let next = chain.last?.userInfo[NSUnderlyingErrorKey] as? NSError {
            chain.append(next)
        }
        return chain
    }

    private static func httpStatus(of error: NSError) -> Int? {
        for value in error.userInfo.values {
            if let response = value as? HTTPURLResponse, let status = validStatus(response.statusCode) {
                return status
            }
        }
        if let status = error.userInfo["statusCode"] as? Int, let valid = validStatus(status) {
            return valid
        }
        let selector = NSSelectorFromString("httpResponse")
        if error.responds(to: selector),
           let response = error.value(forKey: "httpResponse") as? HTTPURLResponse,
           let status = validStatus(response.statusCode) {
            return status
        }
        if let text = error.userInfo[NSLocalizedFailureReasonErrorKey] as? String {
            return httpStatusCode(in: text)
        }
        return nil
    }

    /// Reads a 3-digit status from App Check's failure-reason line. The rest of the text is dropped.
    private static func httpStatusCode(in text: String) -> Int? {
        guard let range = text.range(of: "HTTP status code: ") else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber }
        guard let status = Int(digits) else { return nil }
        return validStatus(status)
    }

    private static func validStatus(_ code: Int) -> Int? {
        (100..<600).contains(code) ? code : nil
    }
}

struct FeedbackCallFailure: Error {
    var error: FeedbackError
    var detail: FeedbackFailureDetail
}
