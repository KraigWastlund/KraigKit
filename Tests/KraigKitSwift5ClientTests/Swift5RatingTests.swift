import KraigRating
import XCTest

@MainActor
final class Swift5RatingTests: XCTestCase {
    func testRatingGateFromSwift5() {
        let store = MemoryRatingStore()
        let gate = RatingGate(
            policy: RatingPolicy(significantEventThreshold: 1, cooldown: 30, oncePerVersion: true, suppressOnFirstLaunch: true),
            store: store,
            version: "3.1",
            now: { Date(timeIntervalSince1970: 100) }
        )
        gate.noteLaunch()
        gate.recordSignificantEvent()
        XCTAssertEqual(gate.eligibility(), .firstLaunch)
        let requester = Swift5ReviewRequester()
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))

        gate.noteLaunch()
        XCTAssertTrue(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 1)
        XCTAssertEqual(gate.eligibility(), .alreadyPromptedThisVersion)

        gate.suppression = .midActivity
        XCTAssertEqual(gate.eligibility(), .suppressed(.midActivity))
        gate.suppression = .afterNegativeMoment
        XCTAssertEqual(gate.eligibility(), .suppressed(.afterNegativeMoment))
        gate.suppression = .none

        let again = ClosureReviewRequester {}
        XCTAssertFalse(gate.requestReviewIfEligible(using: again))
        XCTAssertEqual(store.snapshot.lastPromptVersion, "3.1")
    }
}

@MainActor
private final class Swift5ReviewRequester: ReviewRequesting {
    var calls = 0
    func requestReview() { calls += 1 }
}
