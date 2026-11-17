import FirebaseCore
import Foundation
@preconcurrency import FirebaseFunctions

/// Calls the `feedbackToGithub` callable in the app's Firebase project.
/// If Firebase is not configured, or the function is not deployed, this throws and does not crash.
@MainActor
public final class CallableFeedbackTransport: FeedbackTransport {
    public let functionName: String

    public init(functionName: String = "feedbackToGithub") {
        self.functionName = functionName
    }

    public func submit(_ payload: FeedbackPayload) async throws {
        guard FirebaseApp.app() != nil else {
            throw FeedbackError.notConfigured
        }
        let callable = Functions.functions().httpsCallable(functionName)
        do {
            _ = try await callable.call(payload.wire)
        } catch let error as FeedbackError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    static func map(_ error: Error) -> FeedbackError {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain else { return .unavailable }
        switch FunctionsErrorCode(rawValue: nsError.code) {
        case .notFound, .unavailable, .internal, .deadlineExceeded, .unknown, .cancelled, .dataLoss, .unimplemented, .aborted:
            return .unavailable
        case .resourceExhausted:
            return .rateLimited(until: Date().addingTimeInterval(60))
        case .unauthenticated, .failedPrecondition, .permissionDenied, .invalidArgument, .alreadyExists, .outOfRange:
            return .rejected
        default:
            return .unavailable
        }
    }
}
