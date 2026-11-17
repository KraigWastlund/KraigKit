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
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "KraigFeedback.") {
        self.defaults = defaults
        self.prefix = prefix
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

    public var rateLimitKey: String {
        get {
            if let existing = defaults.string(forKey: prefix + "rateLimitKey"), !existing.isEmpty {
                return existing
            }
            let created = UUID().uuidString
            defaults.set(created, forKey: prefix + "rateLimitKey")
            return created
        }
        set { defaults.set(newValue, forKey: prefix + "rateLimitKey") }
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
