import Foundation

/// One recent log line. `message` is already redacted.
public struct LogEntry: Sendable, Equatable {
    public let timestamp: Date
    public let level: LogLevel
    public let category: String
    public let message: String
    /// `#fileID` of the call site (`Module/File.swift`), not a filesystem path.
    public let fileID: String
    public let function: String
    public let line: UInt

    public init(
        timestamp: Date,
        level: LogLevel,
        category: String,
        message: String,
        fileID: String,
        function: String,
        line: UInt
    ) {
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.message = message
        self.fileID = fileID
        self.function = function
        self.line = line
    }
}

/// A recoverable error forwarded to sinks. `message` is already redacted.
///
/// The original `userInfo` is not copied. It often holds emails, tokens, or request URLs.
public struct LoggedError: Sendable, Equatable {
    public let domain: String
    public let code: Int
    public let message: String
    public let category: String
    public let fileID: String
    public let function: String
    public let line: UInt

    public init(
        domain: String,
        code: Int,
        message: String,
        category: String,
        fileID: String,
        function: String,
        line: UInt
    ) {
        self.domain = domain
        self.code = code
        self.message = message
        self.category = category
        self.fileID = fileID
        self.function = function
        self.line = line
    }

    /// Redacted message plus domain and code, for the ring buffer and breadcrumbs.
    public var summary: String {
        "\(message) (\(domain) \(code))"
    }
}

/// Extra destination for log lines and recorded errors.
///
/// Sinks are called on the thread that logged, which is not the main thread.
/// Conformers must be safe to call from any thread.
public protocol LogSink: Sendable {
    func log(_ entry: LogEntry)
    func record(_ error: LoggedError)
}

extension LogSink {
    /// Default no-op so a sink can observe lines without recording errors.
    public func record(_ error: LoggedError) {}
}
