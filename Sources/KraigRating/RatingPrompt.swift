import StoreKit
import SwiftUI

extension View {
    /// When `token` changes, asks for a review if ``RatingGate`` says the moment is allowed.
    /// Uses SwiftUI's `requestReview` action.
    public func kraigRatingPrompt(when token: Int, gate: RatingGate) -> some View {
        modifier(RatingPromptModifier(token: token, gate: gate))
    }
}

private struct RatingPromptModifier: ViewModifier {
    @Environment(\.requestReview) private var requestReview
    let token: Int
    let gate: RatingGate

    func body(content: Content) -> some View {
        content.onChange(of: token) { _, _ in
            let requester = ClosureReviewRequester {
                requestReview()
            }
            _ = gate.requestReviewIfEligible(using: requester)
        }
    }
}
