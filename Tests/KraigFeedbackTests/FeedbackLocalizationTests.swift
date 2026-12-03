import XCTest
@testable import KraigFeedback

final class FeedbackLocalizationTests: XCTestCase {
    func testMissingKeysUseTheDefaultAndDoNotFormatTheCodeLine() {
        let bundle = Bundle(for: FeedbackLocalizationTests.self)
        let plain = FeedbackLocalization.string(
            "kraigkit.not-a-catalog-key",
            default: "Fallback text",
            comment: "test",
            appBundle: bundle,
            moduleBundle: bundle
        )
        XCTAssertEqual(plain, "Fallback text")

        let line = FeedbackLocalization.format(
            "Error code: %@",
            default: "Error code: %@",
            comment: "test",
            "com.example 1 % leftover",
            appBundle: bundle,
            moduleBundle: bundle
        )
        XCTAssertEqual(line, "Error code: com.example 1 % leftover")
        XCTAssertFalse(line.contains("token"))
    }

    func testCatalogDefaultsStayEnglish() {
        XCTAssertEqual(FeedbackSentConfirmation.defaultMessage, "Thanks! Feedback sent.")
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(
            FeedbackRateLimitGate.explanation(FeedbackRateLimitGate(kind: .cooldown, until: now.addingTimeInterval(5)), now: now),
            "Please wait 5 seconds before sending more feedback."
        )
        XCTAssertEqual(
            FeedbackRateLimitGate.explanation(FeedbackRateLimitGate(kind: .dailyCap, until: now), now: now),
            "You've reached today's feedback limit. You can send more tomorrow."
        )
        let detail = FeedbackFailureDetail(
            error: FeedbackFailureDetail.Link(domain: "com.firebase.functions", code: 16)
        )
        XCTAssertTrue(detail.localizedCodeLine.hasPrefix("Error code:"))
        XCTAssertTrue(detail.localizedCodeLine.contains("com.firebase.functions 16"))
    }
}
