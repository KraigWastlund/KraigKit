import XCTest
@testable import KraigFeedback

@MainActor
final class FeedbackSentConfirmationTests: XCTestCase {
    func testDefaultConfirmationIsOnAndBrief() {
        let confirmation = FeedbackSentConfirmation.standard
        XCTAssertEqual(confirmation.message, "Thanks! Feedback sent.")
        XCTAssertEqual(confirmation.duration, FeedbackSentConfirmation.defaultDuration)
        XCTAssertGreaterThanOrEqual(confirmation.duration, 1.5)
        XCTAssertLessThanOrEqual(confirmation.duration, 2)
        XCTAssertEqual(FeedbackSentConfirmation().message, confirmation.message)
    }

    func testSendStaysDisabledWhileSendingAndDuringTheConfirmation() {
        XCTAssertTrue(FeedbackFormView.sendIsEnabled(.idle, confirmation: .standard))
        XCTAssertTrue(FeedbackFormView.sendIsEnabled(.failed(.unavailable), confirmation: .standard))
        XCTAssertFalse(FeedbackFormView.sendIsEnabled(.sending, confirmation: .standard))
        XCTAssertFalse(FeedbackFormView.sendIsEnabled(.sending, confirmation: nil))
        XCTAssertFalse(FeedbackFormView.sendIsEnabled(.sent, confirmation: .standard))
        XCTAssertTrue(FeedbackFormView.sendIsEnabled(.sent, confirmation: nil))
        XCTAssertTrue(FeedbackFormView.showsSentConfirmation(.sent, confirmation: .standard))
        XCTAssertFalse(FeedbackFormView.showsSentConfirmation(.sent, confirmation: nil))
        XCTAssertFalse(FeedbackFormView.showsSentConfirmation(.sending, confirmation: .standard))
    }

    func testSendingShowsTheCenteredOverlayAndHidesTheStatusLine() {
        XCTAssertTrue(FeedbackFormView.showsSendingOverlay(.sending))
        XCTAssertFalse(FeedbackFormView.showsSendingOverlay(.idle))
        XCTAssertFalse(FeedbackFormView.showsSendingOverlay(.sent))
        XCTAssertFalse(FeedbackFormView.showsSendingOverlay(.failed(.unavailable)))
        XCTAssertFalse(FeedbackFormView.showsStatusLine(.sending))
        XCTAssertTrue(FeedbackFormView.showsStatusLine(.idle))
        XCTAssertTrue(FeedbackFormView.showsStatusLine(.sent))
        XCTAssertTrue(FeedbackFormView.showsStatusLine(.failed(.unavailable)))
    }

    func testConfirmationAnnouncesWaitsThenCloses() async {
        var announced: [String] = []
        var slept: [TimeInterval] = []
        var events: [String] = []
        await FeedbackSentDismissal.perform(
            message: "Thanks! Feedback sent.",
            duration: 1.75,
            sleep: { slept.append($0) },
            announce: { announced.append($0) },
            onSent: { events.append("sent") },
            dismiss: { events.append("dismiss") }
        )
        XCTAssertEqual(announced, ["Thanks! Feedback sent."])
        XCTAssertEqual(slept, [1.75])
        XCTAssertEqual(events, ["sent", "dismiss"])
    }

    func testNegativeDurationDoesNotWait() async {
        var slept: [TimeInterval] = []
        await FeedbackSentDismissal.perform(
            message: "Thanks",
            duration: -4,
            sleep: { slept.append($0) },
            announce: { _ in },
            onSent: {},
            dismiss: {}
        )
        XCTAssertEqual(slept, [0])
    }

    func testCancelledConfirmationDoesNotCloseTheSheet() async {
        var dismissed = false
        var sent = false
        let task = Task { @MainActor in
            await FeedbackSentDismissal.perform(
                message: "Thanks! Feedback sent.",
                duration: 1.75,
                sleep: { _ in
                    try? await Task.sleep(for: .seconds(30))
                },
                announce: { _ in },
                onSent: { sent = true },
                dismiss: { dismissed = true }
            )
        }
        task.cancel()
        await task.value
        XCTAssertFalse(sent)
        XCTAssertFalse(dismissed)
    }

    func testRateLimitDisablesSendAndKeepsTheConfirmationVisible() {
        XCTAssertFalse(FeedbackFormView.sendIsEnabled(.idle, confirmation: .standard, rateLimited: true))
        XCTAssertFalse(FeedbackFormView.sendIsEnabled(.sent, confirmation: .standard, rateLimited: true))
        XCTAssertTrue(FeedbackFormView.sendIsEnabled(.idle, confirmation: .standard, rateLimited: false))
        XCTAssertTrue(FeedbackFormView.showsSentConfirmation(.idle, confirmation: .standard, rateLimited: true), "reopening during a wait still shows Feedback sent")
        XCTAssertTrue(FeedbackFormView.showsSentConfirmation(.sent, confirmation: .standard, rateLimited: true))
        XCTAssertFalse(FeedbackFormView.shouldAutoDismissAfterSend(rateLimited: true))
        XCTAssertTrue(FeedbackFormView.shouldAutoDismissAfterSend(rateLimited: false))
    }

    func testCooldownAndDailyCapCopy() {
        let now = Date(timeIntervalSince1970: 1_000)
        let cooldown = FeedbackRateLimitGate(kind: .cooldown, until: now.addingTimeInterval(12.2))
        XCTAssertEqual(cooldown.secondsRemaining(at: now), 13)
        XCTAssertEqual(
            FeedbackRateLimitGate.explanation(cooldown, now: now),
            "Please wait 13 seconds before sending more feedback."
        )
        let cap = FeedbackRateLimitGate(kind: .dailyCap, until: now.addingTimeInterval(3_600))
        XCTAssertEqual(
            FeedbackRateLimitGate.explanation(cap, now: now),
            "You've reached today's feedback limit. You can send more tomorrow."
        )
    }
}
