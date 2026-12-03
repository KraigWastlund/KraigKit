import Foundation

/// The confirmation ``FeedbackFormView`` shows after a successful send (checkmark and this message).
/// When a client rate limit applies, an explanation is shown under the message and the sheet stays up.
/// Otherwise the sheet closes after ``duration``. Pass nil for `sentConfirmation` to skip the overlay.
public struct FeedbackSentConfirmation: Equatable, Sendable {
    /// How long the confirmation stays up before the sheet closes. The default is between 1.5 and 2 seconds.
    public static let defaultDuration: TimeInterval = 1.75

    public var message: String
    public var duration: TimeInterval

    public init(message: String = FeedbackSentConfirmation.defaultMessage, duration: TimeInterval = FeedbackSentConfirmation.defaultDuration) {
        self.message = message
        self.duration = duration
    }

    public static var standard: FeedbackSentConfirmation {
        FeedbackSentConfirmation()
    }

    /// Localized "Thanks! Feedback sent." The app's catalog wins when it has this key; otherwise the module catalog is used.
    public static var defaultMessage: String {
        FeedbackLocalization.string(
            "Thanks! Feedback sent.",
            default: "Thanks! Feedback sent.",
            comment: "Confirmation after feedback is sent. Shown with a checkmark. A rate-limit explanation may appear under it."
        )
    }
}

/// Runs the success confirmation: announce, wait, tell the app, then close.
/// The view uses this. Tests pass their own wait and announce.
enum FeedbackSentDismissal {
    @MainActor static func perform(
        message: String,
        duration: TimeInterval,
        sleep: @MainActor (TimeInterval) async -> Void,
        announce: @MainActor (String) async -> Void,
        onSent: @MainActor () -> Void,
        dismiss: @MainActor () -> Void
    ) async {
        await announce(message)
        guard !Task.isCancelled else { return }
        await sleep(max(0, duration))
        guard !Task.isCancelled else { return }
        onSent()
        dismiss()
    }
}
