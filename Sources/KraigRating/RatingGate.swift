import Foundation
import KraigLogging
import StoreKit
#if os(iOS)
import UIKit
#endif

/// Asks the system for a review only when the policy allows it.
///
/// The app calls ``noteLaunch()`` once per launch, ``recordSignificantEvent()`` at moments it
/// considers positive, and ``requestReviewIfEligible(using:)`` only when it is ready to ask.
/// Set ``suppression`` to ``RatingSuppression/midActivity`` or ``RatingSuppression/afterNegativeMoment``
/// so a call during those moments does nothing.
@MainActor
public final class RatingGate {
    public let policy: RatingPolicy
    public let version: String
    public var suppression: RatingSuppression
    private let store: any RatingStateStoring
    private let now: () -> Date
    private let log: Log?
    private var snapshot: RatingSnapshot

    public init(
        policy: RatingPolicy = RatingPolicy(),
        store: any RatingStateStoring,
        version: String,
        now: @escaping () -> Date = { Date() },
        log: Log? = nil
    ) {
        self.policy = policy
        self.store = store
        self.version = version
        self.now = now
        self.log = log
        self.suppression = .none
        self.snapshot = store.load()
        alignEventsToVersion()
    }

    /// Call once each time the app launches. The first recorded launch cannot prompt.
    public func noteLaunch() {
        snapshot.launchCount += 1
        store.save(snapshot)
    }

    /// Counts one positive event the app defined. This does not present a prompt.
    public func recordSignificantEvent() {
        alignEventsToVersion()
        snapshot.significantEventCount += 1
        store.save(snapshot)
    }

    public func eligibility(at date: Date? = nil) -> RatingEligibility {
        alignEventsToVersion()
        let moment = date ?? now()
        if suppression != .none {
            return .suppressed(suppression)
        }
        if policy.suppressOnFirstLaunch && snapshot.launchCount < 2 {
            return .firstLaunch
        }
        if policy.oncePerVersion, snapshot.lastPromptVersion == version {
            return .alreadyPromptedThisVersion
        }
        if let last = snapshot.lastPromptDate {
            let cooldown = max(0, policy.cooldown)
            let until = last.addingTimeInterval(cooldown)
            if moment < until {
                return .coolingDown(until: until)
            }
        }
        let required = max(1, policy.significantEventThreshold)
        if snapshot.significantEventCount < required {
            return .needsMoreEvents(current: snapshot.significantEventCount, required: required)
        }
        return .eligible
    }

    /// Presents a review when ``eligibility(at:)`` is ``RatingEligibility/eligible``.
    /// Returns true only when the requester was called.
    @discardableResult
    public func requestReviewIfEligible(using requester: any ReviewRequesting, at date: Date? = nil) -> Bool {
        let decision = eligibility(at: date)
        switch decision {
        case .eligible:
            requester.requestReview()
            let moment = date ?? now()
            snapshot.lastPromptDate = moment
            snapshot.lastPromptVersion = version
            store.save(snapshot)
            log?.info("rating prompted", category: "rating")
            return true
        case .firstLaunch:
            log?.info("rating skipped first-launch", category: "rating")
        case .needsMoreEvents:
            log?.info("rating skipped needs-events", category: "rating")
        case .alreadyPromptedThisVersion:
            log?.info("rating skipped already-this-version", category: "rating")
        case .coolingDown:
            log?.info("rating skipped cooling-down", category: "rating")
        case .suppressed(let reason):
            log?.info("rating skipped suppressed \(reason.rawValue, privacy: .public)", category: "rating")
        }
        return false
    }

    private func alignEventsToVersion() {
        guard snapshot.eventVersion != version else { return }
        snapshot.eventVersion = version
        snapshot.significantEventCount = 0
        store.save(snapshot)
    }
}

@MainActor
public protocol ReviewRequesting {
    func requestReview()
}

/// Calls `AppStore.requestReview` on iOS 18 and later, and `SKStoreReviewController` on iOS 17.
@MainActor
public final class SystemReviewRequester: ReviewRequesting {
    public init() {}

    public func requestReview() {
        #if os(iOS)
        guard let scene = Self.foregroundScene() else { return }
        if #available(iOS 18.0, *) {
            AppStore.requestReview(in: scene)
        } else {
            SKStoreReviewController.requestReview(in: scene)
        }
        #endif
    }

    #if os(iOS)
    private static func foregroundScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
    #endif
}

@MainActor
public struct ClosureReviewRequester: ReviewRequesting {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public func requestReview() {
        action()
    }
}
