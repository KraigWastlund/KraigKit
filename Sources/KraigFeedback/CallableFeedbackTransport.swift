import FirebaseCore
import Foundation
@preconcurrency import FirebaseAppCheck
@preconcurrency import FirebaseFunctions

/// Supplies the limited-use App Check token for a feedback send.
/// Debug builds and tests pass their own. The live one calls `AppCheck.limitedUseToken()`.
/// The token string is not logged.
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
/// Functions SDK does the one limited-use App Check fetch. An injected token source is that
/// one fetch instead, and the SDK is not asked for another limited-use token.
/// If Firebase is not configured, or the function is not deployed, this throws and does not crash.
@MainActor
public final class CallableFeedbackTransport: FeedbackTransport {
    public let functionName: String

    private let isConfigured: @MainActor () -> Bool
    /// Set only when the app injects a token source. Nil means the Functions SDK fetches the one limited-use token.
    private let limitedUseToken: (@MainActor () async throws -> String)?
    private let call: @MainActor (FeedbackPayload) async throws -> Void

    /// The SDK fetches the one limited-use token (`requireLimitedUseAppCheckTokens`).
    public convenience init(functionName: String = "feedbackToGithub") {
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
            limitedUseToken: nil,
            call: { payload in
                let callable = Self.makeCallable(
                    named: functionName,
                    sdkLimitedUseToken: Self.attachesSDKLimitedUseToken(hasInjectedToken: false)
                )
                _ = try await callable.call(payload.wire)
            }
        )
    }

    /// Uses this provider for the one App Check fetch. The SDK is not asked for a second limited-use token.
    public convenience init(
        functionName: String = "feedbackToGithub",
        appCheckTokens: any FeedbackAppCheckTokenProviding
    ) {
        let tokens = appCheckTokens
        self.init(
            functionName: functionName,
            limitedUseToken: { try await tokens.limitedUseToken() }
        )
    }

    /// Same as the provider initializer, with the token fetch passed as a closure.
    public convenience init(
        functionName: String = "feedbackToGithub",
        limitedUseToken: @escaping @MainActor () async throws -> String
    ) {
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
            limitedUseToken: limitedUseToken,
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
    /// `limitedUseToken` nil is the default send: the callable is the only App Check fetch.
    init(
        functionName: String,
        isConfigured: @escaping @MainActor () -> Bool,
        limitedUseToken: (@MainActor () async throws -> String)? = nil,
        call: @escaping @MainActor (FeedbackPayload) async throws -> Void
    ) {
        self.functionName = functionName
        self.isConfigured = isConfigured
        self.limitedUseToken = limitedUseToken
        self.call = call
    }

    /// The options used when the SDK fetches the limited-use token.
    static func limitedUseOptions() -> HTTPSCallableOptions {
        HTTPSCallableOptions(requireLimitedUseAppCheckTokens: true)
    }

    /// True when this send should ask the SDK for a limited-use token. False when the app already supplied one fetch.
    static func attachesSDKLimitedUseToken(hasInjectedToken: Bool) -> Bool {
        !hasInjectedToken
    }

    static func makeCallable(named name: String, sdkLimitedUseToken: Bool) -> HTTPSCallable {
        if sdkLimitedUseToken {
            return Functions.functions().httpsCallable(name, options: limitedUseOptions())
        }
        return Functions.functions().httpsCallable(name)
    }

    public func submit(_ payload: FeedbackPayload) async throws {
        guard isConfigured() else {
            throw FeedbackError.notConfigured
        }
        if let limitedUseToken {
            do {
                // One fetch. The string is not logged and the SDK is not asked for another limited-use token.
                _ = try await limitedUseToken()
            } catch let error as FeedbackError {
                throw error
            } catch {
                let classified = FeedbackFailureDetail.classify(error)
                throw FeedbackCallFailure(error: classified.error, detail: classified.detail)
            }
        }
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
