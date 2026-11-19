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
/// Every call is created with ``HTTPSCallableOptions/requireLimitedUseAppCheckTokens`` so the
/// Functions SDK attaches a fresh limited-use App Check token. A cached token is consumed by the
/// function and refused from the second send on.
/// If Firebase is not configured, or the function is not deployed, this throws and does not crash.
@MainActor
public final class CallableFeedbackTransport: FeedbackTransport {
    public let functionName: String

    private let isConfigured: @MainActor () -> Bool
    private let limitedUseToken: @MainActor () async throws -> String
    private let call: @MainActor (FeedbackPayload) async throws -> Void

    public convenience init(
        functionName: String = "feedbackToGithub",
        appCheckTokens: any FeedbackAppCheckTokenProviding = FirebaseLimitedUseAppCheckToken()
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
                let callable = Functions.functions().httpsCallable(
                    functionName,
                    options: Self.limitedUseOptions()
                )
                _ = try await callable.call(payload.wire)
            }
        )
    }

    /// Tests pass `isConfigured` and `call` so they can classify errors without a Firebase app.
    init(
        functionName: String,
        isConfigured: @escaping @MainActor () -> Bool,
        limitedUseToken: @escaping @MainActor () async throws -> String = { "" },
        call: @escaping @MainActor (FeedbackPayload) async throws -> Void
    ) {
        self.functionName = functionName
        self.isConfigured = isConfigured
        self.limitedUseToken = limitedUseToken
        self.call = call
    }

    /// The options used for every send. Limited-use tokens are required.
    static func limitedUseOptions() -> HTTPSCallableOptions {
        HTTPSCallableOptions(requireLimitedUseAppCheckTokens: true)
    }

    public func submit(_ payload: FeedbackPayload) async throws {
        guard isConfigured() else {
            throw FeedbackError.notConfigured
        }
        do {
            // The string is discarded. The callable still attaches the SDK's limited-use token.
            // A thrown fetch error is classified, and the token is never logged.
            _ = try await limitedUseToken()
        } catch let error as FeedbackError {
            throw error
        } catch {
            let classified = FeedbackFailureDetail.classify(error)
            throw FeedbackCallFailure(error: classified.error, detail: classified.detail)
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
