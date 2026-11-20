import FirebaseCore
import Foundation
@preconcurrency import FirebaseAppCheck
@preconcurrency import FirebaseFunctions

/// A stand-in token source for Debug and tests.
/// `httpsCallable` cannot attach this token. The transport does not call ``limitedUseToken()``
/// on send, because that fetch would be thrown away. The Functions SDK still fetches the one
/// limited-use token. Injection only keeps the call site, and App Check failures are still
/// mapped from the SDK error.
@MainActor
public protocol FeedbackAppCheckTokenProviding: AnyObject {
    func limitedUseToken() async throws -> String
}

/// The real limited-use token from Firebase App Check.
@MainActor
public final class FirebaseLimitedUseAppCheckToken: FeedbackAppCheckTokenProviding {
    public init() {}

    public func limitedUseToken() async throws -> String {
        try await AppCheck.appCheck().limitedUseToken().token
    }
}

/// Calls the `feedbackToGithub` callable in the app's Firebase project.
/// The default send uses ``HTTPSCallableOptions/requireLimitedUseAppCheckTokens`` so the
/// Functions SDK does the one limited-use App Check fetch and attaches that token.
/// ``HTTPSCallableOptions`` has no field for a caller-supplied token, so an injected
/// `appCheckTokens` or `limitedUseToken` is not fetched. The callable still requires a
/// limited-use token. SDK App Check errors still map to ``FeedbackError/appCheck``.
/// If Firebase is not configured, or the function is not deployed, this throws and does not crash.
@MainActor
public final class CallableFeedbackTransport: FeedbackTransport {
    public let functionName: String

    private let isConfigured: @MainActor () -> Bool
    /// Present when the app passed a token source. Never called: the SDK cannot send that token.
    private let hasInjectedTokenSource: Bool
    private let simulateAppCheckFailure: Bool
    private let call: @MainActor (FeedbackPayload) async throws -> Void

    /// The SDK fetches the one limited-use token (`requireLimitedUseAppCheckTokens`).
    /// Pass `simulateAppCheckFailure` to throw ``FeedbackError/appCheck`` before the Firebase check and before any call.
    /// The simulated failure includes HTTP 403. The default does not simulate a failure.
    public convenience init(
        functionName: String = "feedbackToGithub",
        simulateAppCheckFailure: Bool = false
    ) {
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
            simulateAppCheckFailure: simulateAppCheckFailure,
            call: { payload in
                let callable = Self.makeCallable(
                    named: functionName,
                    sdkLimitedUseToken: Self.attachesSDKLimitedUseToken(hasInjectedToken: false)
                )
                _ = try await callable.call(payload.wire)
            }
        )
    }

    /// Kept so existing call sites compile. The provider is not asked for a token.
    /// The SDK still fetches and attaches the one limited-use token.
    @available(*, deprecated, message: "httpsCallable cannot attach this token. Every send uses requireLimitedUseAppCheckTokens. Use simulateAppCheckFailure to exercise an App Check failure.")
    public convenience init(
        functionName: String = "feedbackToGithub",
        appCheckTokens: any FeedbackAppCheckTokenProviding
    ) {
        _ = appCheckTokens
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
            call: { payload in
                let callable = Self.makeCallable(
                    named: functionName,
                    sdkLimitedUseToken: Self.attachesSDKLimitedUseToken(hasInjectedToken: true)
                )
                _ = try await callable.call(payload.wire)
            }
        )
    }

    /// Kept so existing call sites compile. The closure is not called.
    /// The SDK still fetches and attaches the one limited-use token.
    @available(*, deprecated, message: "httpsCallable cannot attach this token. Every send uses requireLimitedUseAppCheckTokens. Use simulateAppCheckFailure to exercise an App Check failure.")
    public convenience init(
        functionName: String = "feedbackToGithub",
        limitedUseToken: @escaping @MainActor () async throws -> String
    ) {
        _ = limitedUseToken
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
            call: { payload in
                let callable = Self.makeCallable(
                    named: functionName,
                    sdkLimitedUseToken: Self.attachesSDKLimitedUseToken(hasInjectedToken: true)
                )
                _ = try await callable.call(payload.wire)
            }
        )
    }

    /// Tests pass `isConfigured` and `call` so they can classify errors without a Firebase app.
    /// `limitedUseToken`, when set, is not called. The callable remains the only fetch.
    init(
        functionName: String,
        isConfigured: @escaping @MainActor () -> Bool,
        limitedUseToken: (@MainActor () async throws -> String)? = nil,
        simulateAppCheckFailure: Bool = false,
        call: @escaping @MainActor (FeedbackPayload) async throws -> Void
    ) {
        _ = limitedUseToken
        self.functionName = functionName
        self.isConfigured = isConfigured
        self.hasInjectedTokenSource = limitedUseToken != nil
        self.simulateAppCheckFailure = simulateAppCheckFailure
        self.call = call
    }

    /// The options used when the SDK fetches the limited-use token.
    static func limitedUseOptions() -> HTTPSCallableOptions {
        HTTPSCallableOptions(requireLimitedUseAppCheckTokens: true)
    }

    /// The SDK always fetches the limited-use token. A custom token cannot be attached, so injection does not turn this off.
    static func attachesSDKLimitedUseToken(hasInjectedToken: Bool) -> Bool {
        _ = hasInjectedToken
        return true
    }

    /// The error ``submit`` throws when ``simulateAppCheckFailure`` is set.
    /// The status is 403 so the code line includes `http 403`, matching an App Check rejection.
    static func simulatedAppCheckFailure() -> FeedbackCallFailure {
        let error = NSError(
            domain: FeedbackFailureDetail.appCheckDomain,
            code: 0,
            userInfo: [
                "statusCode": 403,
                NSLocalizedFailureReasonErrorKey: "HTTP status code: 403",
            ]
        )
        let classified = FeedbackFailureDetail.classify(error)
        return FeedbackCallFailure(error: classified.error, detail: classified.detail)
    }

    static func makeCallable(named name: String, sdkLimitedUseToken: Bool) -> HTTPSCallable {
        if sdkLimitedUseToken {
            return Functions.functions().httpsCallable(name, options: limitedUseOptions())
        }
        return Functions.functions().httpsCallable(name)
    }

    public func submit(_ payload: FeedbackPayload) async throws {
        // Before the Firebase check, so a test without a configured app still gets `.appCheck`.
        if simulateAppCheckFailure {
            throw Self.simulatedAppCheckFailure()
        }
        guard isConfigured() else {
            throw FeedbackError.notConfigured
        }
        // `hasInjectedTokenSource` does not add a fetch. App Check failures are classified from the SDK error.
        _ = hasInjectedTokenSource
        do {
            try await call(payload)
        } catch let error as FeedbackError {
            throw error
        } catch {
            let classified = FeedbackFailureDetail.classify(error)
            throw FeedbackCallFailure(error: classified.error, detail: classified.detail)
        }
    }
}
