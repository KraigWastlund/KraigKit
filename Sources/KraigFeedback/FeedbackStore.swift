import Foundation

@MainActor
public protocol FeedbackTransport: AnyObject {
    func submit(_ payload: FeedbackPayload) async throws
}

@MainActor
public protocol FeedbackStateStoring: AnyObject {
    var draft: String { get set }
    var rateLimitKey: String { get set }
    var submissionDates: [Date] { get set }
}

@MainActor
public final class MemoryFeedbackStore: FeedbackStateStoring {
    public var draft: String
    public var rateLimitKey: String
    public var submissionDates: [Date]

    public init(draft: String = "", rateLimitKey: String = UUID().uuidString, submissionDates: [Date] = []) {
        self.draft = draft
        self.rateLimitKey = rateLimitKey
        self.submissionDates = submissionDates
    }
}

@MainActor
public final class UserDefaultsFeedbackStore: FeedbackStateStoring {
    /// The rate-limit id rotates after this long with no read. One hour.
    public static let defaultIdleInterval: TimeInterval = 60 * 60

    private let defaults: UserDefaults
    private let prefix: String
    /// How long a rate-limit id survives with no read. The default is one hour, so the id is not a lifetime identifier.
    public let idleInterval: TimeInterval
    private let now: @MainActor () -> Date

    public init(
        defaults: UserDefaults = .standard,
        prefix: String = "KraigFeedback.",
        idleInterval: TimeInterval = UserDefaultsFeedbackStore.defaultIdleInterval,
        now: @escaping @MainActor () -> Date = { @MainActor in Date() }
    ) {
        self.defaults = defaults
        self.prefix = prefix
        self.idleInterval = idleInterval
        self.now = now
    }

    public var draft: String {
        get { defaults.string(forKey: prefix + "draft") ?? "" }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: prefix + "draft")
            } else {
                defaults.set(newValue, forKey: prefix + "draft")
            }
        }
    }

    /// A random id for server rate limiting. Reading it counts as use.
    /// After ``idleInterval`` with no read, or when the id has no last-used time, the next read replaces it.
    public var rateLimitKey: String {
        get { currentRateLimitKey() }
        set {
            defaults.set(newValue, forKey: prefix + "rateLimitKey")
            defaults.set(now().timeIntervalSince1970, forKey: prefix + "rateLimitUsedAt")
        }
    }

    private func currentRateLimitKey() -> String {
        let moment = now().timeIntervalSince1970
        let keyName = prefix + "rateLimitKey"
        let usedName = prefix + "rateLimitUsedAt"
        let existing = defaults.string(forKey: keyName)
        let usedAt = defaults.object(forKey: usedName) == nil ? nil : defaults.double(forKey: usedName)
        let limit = max(idleInterval, 0)
        if let existing, !existing.isEmpty, let usedAt, moment - usedAt < limit {
            defaults.set(moment, forKey: usedName)
            return existing
        }
        let created = UUID().uuidString
        defaults.set(created, forKey: keyName)
        defaults.set(moment, forKey: usedName)
        return created
    }

    public var submissionDates: [Date] {
        get {
            let values = defaults.array(forKey: prefix + "submissions") as? [Double] ?? []
            return values.map { Date(timeIntervalSince1970: $0) }
        }
        set {
            defaults.set(newValue.map(\.timeIntervalSince1970), forKey: prefix + "submissions")
        }
    }
}
