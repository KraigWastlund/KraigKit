import Foundation

/// Rules for when a review prompt is allowed. The app chooses the numbers.
/// The kit does not decide which in-app moment counts.
public struct RatingPolicy: Sendable, Equatable {
    /// Significant events required in the current version before a prompt is allowed.
    public var significantEventThreshold: Int
    /// Minimum time after a prompt before another prompt is allowed.
    public var cooldown: TimeInterval
    /// At most one prompt for a given version string.
    public var oncePerVersion: Bool
    /// No prompt on the first recorded launch.
    public var suppressOnFirstLaunch: Bool

    public init(
        significantEventThreshold: Int = 3,
        cooldown: TimeInterval = 60 * 60 * 24 * 120,
        oncePerVersion: Bool = true,
        suppressOnFirstLaunch: Bool = true
    ) {
        self.significantEventThreshold = significantEventThreshold
        self.cooldown = cooldown
        self.oncePerVersion = oncePerVersion
        self.suppressOnFirstLaunch = suppressOnFirstLaunch
    }
}

/// The app sets this around moments that must not ask for a review.
public enum RatingSuppression: String, Sendable, Equatable {
    case none
    /// The app is in the middle of an activity. Set this mid-game.
    case midActivity
    /// The app just had a negative moment. Set this after a fail.
    case afterNegativeMoment
}

public enum RatingEligibility: Sendable, Equatable {
    case eligible
    case firstLaunch
    case needsMoreEvents(current: Int, required: Int)
    case alreadyPromptedThisVersion
    case coolingDown(until: Date)
    case suppressed(RatingSuppression)
}

public struct RatingSnapshot: Sendable, Equatable, Codable {
    public var launchCount: Int
    public var significantEventCount: Int
    public var eventVersion: String
    public var lastPromptDate: Date?
    public var lastPromptVersion: String?

    public init(
        launchCount: Int = 0,
        significantEventCount: Int = 0,
        eventVersion: String = "",
        lastPromptDate: Date? = nil,
        lastPromptVersion: String? = nil
    ) {
        self.launchCount = launchCount
        self.significantEventCount = significantEventCount
        self.eventVersion = eventVersion
        self.lastPromptDate = lastPromptDate
        self.lastPromptVersion = lastPromptVersion
    }

    public static let empty = RatingSnapshot()
}

@MainActor
public protocol RatingStateStoring: AnyObject {
    func load() -> RatingSnapshot
    func save(_ snapshot: RatingSnapshot)
}

@MainActor
public final class MemoryRatingStore: RatingStateStoring {
    public var snapshot: RatingSnapshot

    public init(snapshot: RatingSnapshot = .empty) {
        self.snapshot = snapshot
    }

    public func load() -> RatingSnapshot { snapshot }

    public func save(_ snapshot: RatingSnapshot) {
        self.snapshot = snapshot
    }
}

@MainActor
public final class UserDefaultsRatingStore: RatingStateStoring {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults, key: String = "KraigRating.snapshot") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> RatingSnapshot {
        guard let data = defaults.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(RatingSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    public func save(_ snapshot: RatingSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }
}
