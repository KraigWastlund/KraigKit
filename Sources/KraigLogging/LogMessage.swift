/// A log line that has already been redacted.
///
/// String interpolation is private by default, so a name or user-typed value does not
/// appear unless the call site marks it ``LogPrivacy/public``. Public text is still
/// scanned for emails and key-like secrets. Number and boolean interpolations are kept,
/// because they are not names or free-typed text.
public struct LogMessage: Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByStringInterpolation, CustomStringConvertible {
    /// The line after redaction. This is the only form the kit stores or forwards.
    public let rendered: String

    public init(stringLiteral value: String) {
        rendered = LogRedactor.redact(value)
    }

    public init(stringInterpolation: StringInterpolation) {
        rendered = stringInterpolation.rendered
    }

    public var description: String { rendered }

    public struct StringInterpolation: StringInterpolationProtocol {
        fileprivate var rendered = ""

        public init(literalCapacity: Int, interpolationCount: Int) {
            rendered.reserveCapacity(literalCapacity + interpolationCount * 8)
        }

        public mutating func appendLiteral(_ literal: String) {
            rendered += LogRedactor.redact(literal)
        }

        public mutating func appendInterpolation(_ value: String, privacy: LogPrivacy = .private) {
            rendered += LogRedactor.render(value, privacy: privacy)
        }

        public mutating func appendInterpolation(_ value: String?, privacy: LogPrivacy = .private) {
            guard let value else {
                rendered += "nil"
                return
            }
            appendInterpolation(value, privacy: privacy)
        }

        public mutating func appendInterpolation(_ value: Redacted) {
            _ = value
            rendered += LogRedactor.privatePlaceholder
        }

        public mutating func appendInterpolation(_ value: Int) {
            rendered += String(value)
        }

        public mutating func appendInterpolation(_ value: Int64) {
            rendered += String(value)
        }

        public mutating func appendInterpolation(_ value: UInt) {
            rendered += String(value)
        }

        public mutating func appendInterpolation(_ value: UInt64) {
            rendered += String(value)
        }

        public mutating func appendInterpolation(_ value: Double) {
            rendered += String(value)
        }

        public mutating func appendInterpolation(_ value: Bool) {
            rendered += value ? "true" : "false"
        }
    }
}
