import FirebaseCore
import Foundation
@preconcurrency import FirebaseFunctions

/// Calls the `feedbackToGithub` callable in the app's Firebase project.
/// Every call is created with ``HTTPSCallableOptions/requireLimitedUseAppCheckTokens`` so the
/// Functions SDK attaches a fresh limited-use App Check token. A cached token is consumed by the
/// function and refused from the second send on.
/// If Firebase is not configured, or the function is not deployed, this throws and does not crash.
@MainActor
public final class CallableFeedbackTransport: FeedbackTransport {
    public let functionName: String

    private let isConfigured: @MainActor () -> Bool
    private let call: @MainActor (FeedbackPayload) async throws -> Void

    public convenience init(functionName: String = "feedbackToGithub") {
        self.init(
            functionName: functionName,
            isConfigured: { FirebaseApp.app() != nil },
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
        call: @escaping @MainActor (FeedbackPayload) async throws -> Void
    ) {
        self.functionName = functionName
        self.isConfigured = isConfigured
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
            try await call(payload)
        } catch let error as FeedbackError {
            throw error
        } catch {
            let classified = FeedbackFailureDetail.classify(error)
            throw FeedbackCallFailure(error: classified.error, detail: classified.detail)
        }
    }
}
