/// Severity for a log line. Higher raw values are more severe.
public enum LogLevel: Int, Sendable, Equatable, Hashable, Comparable, CaseIterable, CustomStringConvertible {
    case debug = 0
    case info = 1
    case warning = 2
    case error = 3
    case fault = 4

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var description: String {
        switch self {
        case .debug: "debug"
        case .info: "info"
        case .warning: "warning"
        case .error: "error"
        case .fault: "fault"
        }
    }
}

/// App-defined log category. The kit does not define product-specific categories.
public struct LogCategory: Sendable, Equatable, Hashable, RawRepresentable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public var description: String { rawValue }

    /// Fallback category when a call site has nothing more specific.
    public static let general = LogCategory("general")
}

/// How an interpolated value is allowed to appear in a log line.
public enum LogPrivacy: Sendable, Equatable, Hashable {
    /// Keep the text after stripping emails, tokens, and key-like secrets.
    case `public`
    /// Replace the whole value. Use for names, user-typed text, and anything else that must stay unclear.
    case `private`
    /// Same replacement as ``private``.
    case redacted
}

/// Marks a value that must never appear in a log line. The original text is not stored.
public struct Redacted: Sendable, CustomStringConvertible {
    public init(_ value: String) {
        _ = value
    }

    public var description: String { "<private>" }
}
