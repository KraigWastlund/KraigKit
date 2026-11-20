import KraigLogging
import XCTest
@testable import KraigRating

@MainActor
final class RatingGateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testFirstLaunchNeverPrompts() {
        let gate = makeGate()
        gate.noteLaunch()
        gate.recordSignificantEvent()
        gate.recordSignificantEvent()
        gate.recordSignificantEvent()
        let requester = FakeReviewRequester()
        XCTAssertEqual(gate.eligibility(), .firstLaunch)
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 0)
    }

    func testThresholdThenOncePerVersion() {
        let gate = makeGate(launchCount: 2)
        let requester = FakeReviewRequester()
        gate.recordSignificantEvent()
        gate.recordSignificantEvent()
        XCTAssertEqual(gate.eligibility(), .needsMoreEvents(current: 2, required: 3))
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))

        gate.recordSignificantEvent()
        XCTAssertTrue(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 1)
        XCTAssertEqual(gate.eligibility(), .alreadyPromptedThisVersion)
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 1)
    }

    func testCooldownSurvivesAVersionChange() {
        let store = MemoryRatingStore(snapshot: RatingSnapshot(
            launchCount: 4,
            significantEventCount: 9,
            eventVersion: "1.0",
            lastPromptDate: start,
            lastPromptVersion: "1.0"
        ))
        let clock = Clock(start)
        let gate = RatingGate(
            policy: RatingPolicy(significantEventThreshold: 1, cooldown: 100, oncePerVersion: true),
            store: store,
            version: "1.1",
            now: { clock.date }
        )
        gate.recordSignificantEvent()
        let requester = FakeReviewRequester()
        XCTAssertEqual(gate.eligibility(), .coolingDown(until: start.addingTimeInterval(100)))
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))
        clock.date = start.addingTimeInterval(100)
        XCTAssertTrue(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 1)
        XCTAssertEqual(store.snapshot.lastPromptVersion, "1.1")
    }

    func testSuppressionBlocksMidActivityAndNegativeMoments() {
        let gate = makeGate(launchCount: 3, events: 5)
        let requester = FakeReviewRequester()
        gate.suppression = .midActivity
        XCTAssertEqual(gate.eligibility(), .suppressed(.midActivity))
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))
        gate.suppression = .afterNegativeMoment
        XCTAssertEqual(gate.eligibility(), .suppressed(.afterNegativeMoment))
        XCTAssertFalse(gate.requestReviewIfEligible(using: requester))
        gate.suppression = .none
        XCTAssertTrue(gate.requestReviewIfEligible(using: requester))
        XCTAssertEqual(requester.calls, 1)
    }

    func testVersionChangeResetsTheEventCount() {
        let store = MemoryRatingStore(snapshot: RatingSnapshot(
            launchCount: 3,
            significantEventCount: 10,
            eventVersion: "1.0"
        ))
        let gate = RatingGate(policy: RatingPolicy(significantEventThreshold: 2), store: store, version: "2.0", now: { self.start })
        XCTAssertEqual(gate.eligibility(), .needsMoreEvents(current: 0, required: 2))
        gate.recordSignificantEvent()
        gate.recordSignificantEvent()
        XCTAssertEqual(gate.eligibility(), .eligible)
    }

    func testPrivacyManifestDeclaresUserDefaults() {
        let text = ModulePrivacyManifest.text
        XCTAssertTrue(text.contains("NSPrivacyAccessedAPICategoryUserDefaults"))
        XCTAssertTrue(text.contains("CA92.1"))
        XCTAssertTrue(text.contains("<key>NSPrivacyTracking</key>"))
        XCTAssertTrue(text.contains("<false/>"))
        XCTAssertFalse(text.contains("<true/>"))
    }

    func testUserDefaultsRoundTrip() {
        let defaults = UserDefaults(suiteName: "KraigRatingTests.\(UUID().uuidString)")!
        let store = UserDefaultsRatingStore(defaults: defaults)
        let saved = RatingSnapshot(launchCount: 2, significantEventCount: 4, eventVersion: "1.2", lastPromptDate: start, lastPromptVersion: "1.0")
        store.save(saved)
        let loaded = UserDefaultsRatingStore(defaults: defaults).load()
        XCTAssertEqual(loaded, saved)
    }

    func testLogHasNoPersonalData() {
        let log = Log(subsystem: "test.rating", minimumLevel: .info)
        let gate = makeGate(log: log)
        gate.noteLaunch()
        _ = gate.requestReviewIfEligible(using: FakeReviewRequester())
        let line = log.recentEntries.map(\.message).joined(separator: " ")
        XCTAssertTrue(line.contains("rating skipped first-launch"))
        XCTAssertFalse(line.contains("@"))
    }

    private func makeGate(launchCount: Int = 0, events: Int = 0, log: Log? = nil) -> RatingGate {
        let store = MemoryRatingStore(snapshot: RatingSnapshot(
            launchCount: launchCount,
            significantEventCount: events,
            eventVersion: events == 0 && launchCount == 0 ? "" : "1.0"
        ))
        return RatingGate(
            policy: RatingPolicy(significantEventThreshold: 3, cooldown: 10, oncePerVersion: true),
            store: store,
            version: "1.0",
            now: { self.start },
            log: log
        )
    }
}

@MainActor
private final class FakeReviewRequester: ReviewRequesting {
    var calls = 0
    func requestReview() { calls += 1 }
}

private final class Clock: @unchecked Sendable {
    var date: Date
    init(_ date: Date) { self.date = date }
}
