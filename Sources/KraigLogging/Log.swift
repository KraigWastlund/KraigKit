import Foundation
import os

/// Shared logger. Not isolated to the main actor: call it from any thread.
///
/// Lines below ``minimumLevel`` are dropped before the message is built.
/// Lines that pass are redacted, written to `os.Logger`, forwarded to sinks,
/// and stored in the in-memory ring buffer.
///
/// ``record(error:category:message:file:function:line:)`` always forwards to sinks
/// and always enters the ring buffer. Its console line and sink breadcrumb still
/// follow ``minimumLevel``.
public final class Log: Sendable {
    /// Value passed through to `os.Logger`'s subsystem. The app supplies this.
    public let subsystem: String
    /// Maximum number of redacted lines kept in memory. `0` disables the buffer.
    public let recentEntryLimit: Int

    private let state: OSAllocatedUnfairLock<MutableState>
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - subsystem: `os.Logger` subsystem, usually the app's bundle identifier.
    ///   - minimumLevel: Lines below this level are dropped. Debug builds typically
    ///     pass `.debug`; release builds typically pass `.info`.
    ///   - recentEntryLimit: Capacity of the redacted ring buffer. Values below zero
    ///     are treated as zero.
    ///   - sinks: Destinations called after a line passes the level filter.
    ///   - now: Clock used for ``LogEntry/timestamp``. Tests inject a fixed clock.
    public init(
        subsystem: String,
        minimumLevel: LogLevel = .debug,
        recentEntryLimit: Int = 200,
        sinks: [any LogSink] = [],
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let capacity = max(0, recentEntryLimit)
        self.subsystem = subsystem
        self.recentEntryLimit = capacity
        self.now = now
        state = OSAllocatedUnfairLock(
            initialState: MutableState(
                minimumLevel: minimumLevel,
                entries: [],
                sinks: sinks,
                loggers: [:]
            )
        )
    }

    /// Lines below this level are dropped. Safe to read and write from any thread.
    public var minimumLevel: LogLevel {
        get { state.withLock { $0.minimumLevel } }
        set { state.withLock { $0.minimumLevel = newValue } }
    }

    /// Redacted lines currently in the ring buffer, oldest first.
    public var recentEntries: [LogEntry] {
        state.withLock { $0.entries }
    }

    /// Drops every buffered line. A future feedback sender can call this after attaching them.
    public func clearRecentEntries() {
        state.withLock { $0.entries.removeAll(keepingCapacity: true) }
    }

    /// Adds a sink. Later lines and recorded errors are forwarded to it.
    public func addSink(_ sink: any LogSink) {
        state.withLock { $0.sinks.append(sink) }
    }

    public func debug(
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(.debug, message, category: category, file: file, function: function, line: line)
    }

    public func info(
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(.info, message, category: category, file: file, function: function, line: line)
    }

    public func warning(
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(.warning, message, category: category, file: file, function: function, line: line)
    }

    public func error(
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(.error, message, category: category, file: file, function: function, line: line)
    }

    public func fault(
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(.fault, message, category: category, file: file, function: function, line: line)
    }

    public func log(
        _ level: LogLevel,
        _ message: @autoclosure () -> LogMessage,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        emit(level, message, category: category, file: file, function: function, line: line)
    }

    /// Forwards a recoverable error to every sink and stores a redacted line in the ring buffer.
    ///
    /// Pass `message` when you have a safe description. When it is omitted, the error's
    /// localized description is redacted and used. The original `userInfo` dictionary is
    /// never forwarded.
    public func record(
        error: any Error,
        category: LogCategory,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        store(
            error: error,
            category: category,
            message: nil,
            file: file,
            function: function,
            line: line
        )
    }

    public func record(
        error: any Error,
        category: LogCategory,
        message: LogMessage,
        file: StaticString = #fileID,
        function: StaticString = #function,
        line: UInt = #line
    ) {
        store(
            error: error,
            category: category,
            message: message,
            file: file,
            function: function,
            line: line
        )
    }

    private func emit(
        _ level: LogLevel,
        _ message: () -> LogMessage,
        category: LogCategory,
        file: StaticString,
        function: StaticString,
        line: UInt
    ) {
        guard state.withLock({ level >= $0.minimumLevel }) else { return }
        let entry = makeEntry(
            level: level,
            message: message().rendered,
            category: category,
            file: file,
            function: function,
            line: line
        )
        let delivery = state.withLock { mutable -> Delivery? in
            guard level >= mutable.minimumLevel else { return nil }
            mutable.append(entry, capacity: recentEntryLimit)
            let logger = mutable.logger(subsystem: subsystem, category: entry.category)
            return Delivery(logger: logger, sinks: mutable.sinks)
        }
        guard let delivery, let logger = delivery.logger else { return }
        write(entry, to: logger)
        for sink in delivery.sinks {
            sink.log(entry)
        }
    }

    private func store(
        error: any Error,
        category: LogCategory,
        message: LogMessage?,
        file: StaticString,
        function: StaticString,
        line: UInt
    ) {
        let bridged = error as NSError
        let rendered = message?.rendered ?? LogRedactor.redact(bridged.localizedDescription)
        let logged = LoggedError(
            domain: bridged.domain,
            code: bridged.code,
            message: rendered,
            category: singleLine(category.rawValue),
            fileID: "\(file)",
            function: "\(function)",
            line: line
        )
        let entry = makeEntry(
            level: .error,
            message: logged.summary,
            category: category,
            file: file,
            function: function,
            line: line
        )
        let delivery = state.withLock { mutable -> Delivery in
            mutable.append(entry, capacity: recentEntryLimit)
            let logger: Logger?
            if LogLevel.error >= mutable.minimumLevel {
                logger = mutable.logger(subsystem: subsystem, category: entry.category)
            } else {
                logger = nil
            }
            return Delivery(logger: logger, sinks: mutable.sinks)
        }
        if let logger = delivery.logger {
            write(entry, to: logger)
            for sink in delivery.sinks {
                sink.log(entry)
            }
        }
        for sink in delivery.sinks {
            sink.record(logged)
        }
    }

    private func makeEntry(
        level: LogLevel,
        message: String,
        category: LogCategory,
        file: StaticString,
        function: StaticString,
        line: UInt
    ) -> LogEntry {
        LogEntry(
            timestamp: now(),
            level: level,
            category: singleLine(category.rawValue),
            message: message,
            fileID: "\(file)",
            function: "\(function)",
            line: line
        )
    }

    private func write(_ entry: LogEntry, to logger: Logger) {
        // The line is already redacted. Mark it public so Console shows that text
        // instead of hiding the whole line.
        switch entry.level {
        case .debug:
            logger.debug("\(entry.message, privacy: .public)")
        case .info:
            logger.info("\(entry.message, privacy: .public)")
        case .warning:
            logger.warning("\(entry.message, privacy: .public)")
        case .error:
            logger.error("\(entry.message, privacy: .public)")
        case .fault:
            logger.fault("\(entry.message, privacy: .public)")
        }
    }
}

private struct Delivery: Sendable {
    let logger: Logger?
    let sinks: [any LogSink]
}

private struct MutableState: Sendable {
    var minimumLevel: LogLevel
    var entries: [LogEntry]
    var sinks: [any LogSink]
    var loggers: [String: Logger]

    mutating func append(_ entry: LogEntry, capacity: Int) {
        guard capacity > 0 else { return }
        entries.append(entry)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    mutating func logger(subsystem: String, category: String) -> Logger {
        if let existing = loggers[category] {
            return existing
        }
        let created = Logger(subsystem: subsystem, category: category)
        loggers[category] = created
        return created
    }
}

private func singleLine(_ value: String) -> String {
    guard value.contains(where: \.isNewline) else { return value }
    return value
        .replacingOccurrences(of: "\r\n", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
}
