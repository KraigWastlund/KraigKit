import Foundation

/// Strips emails, tokens, and key-like secrets from text that is allowed to be logged.
///
/// Names and free-typed text are not detectable here. ``LogMessage`` replaces unmarked
/// strings with `<private>` so those values stay out of the log unless a caller opts in.
public enum LogRedactor {
    /// Placeholder for an interpolated value marked private or redacted.
    public static let privatePlaceholder = "<private>"
    /// Placeholder left where an email address was removed.
    public static let emailPlaceholder = "<redacted-email>"
    /// Placeholder left where a token or key-like secret was removed.
    public static let secretPlaceholder = "<redacted-secret>"

    /// Scans `text` and replaces emails and key-like secrets. Other characters stay.
    public static func redact(_ text: String) -> String {
        var result = text
        for rule in rules {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = rule.expression.stringByReplacingMatches(
                in: result,
                range: range,
                withTemplate: rule.template
            )
        }
        if result.contains(where: \.isNewline) {
            result = result
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        }
        return result
    }

    /// Renders one interpolated value under `privacy`.
    public static func render(_ text: String, privacy: LogPrivacy) -> String {
        switch privacy {
        case .public:
            redact(text)
        case .private, .redacted:
            privatePlaceholder
        }
    }
}

private struct RedactionRule {
    let expression: NSRegularExpression
    let template: String
}

/// Longer or more specific shapes run first so a later pass cannot see the secret.
private let rules: [RedactionRule] = [
    rule(
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\bAIza[0-9A-Za-z_-]{35}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\bAKIA[0-9A-Z]{16}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\b(?:sk|rk|pk)_(?:live|test)_[A-Za-z0-9]{8,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\bgh(?:p|o|u|s|r)_[A-Za-z0-9]{20,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\bgithub_pat_[A-Za-z0-9_]{20,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\bxox[baprs]-[A-Za-z0-9-]{10,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\b[Bb]earer\s+[A-Za-z0-9\-._~+/]+=*"#,
        "Bearer \(LogRedactor.secretPlaceholder)"
    ),
    rule(
        #"(?i)\b(access[_-]?token|refresh[_-]?token|id[_-]?token|auth[_-]?token|api[_-]?key|apikey|private[_-]?key|client[_-]?secret|authorization|password|passwd|pwd|secret|token)\b(\s*[:=]\s*)(["']?)([^\s"'&,]+)"#,
        "$1$2$3\(LogRedactor.secretPlaceholder)",
        options: [.caseInsensitive]
    ),
    rule(
        #"(?i)([?&](?:access_token|refresh_token|id_token|api_key|apikey|token|secret|password|code)=)([^&#\s]+)"#,
        "$1\(LogRedactor.secretPlaceholder)",
        options: [.caseInsensitive]
    ),
    rule(
        #"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#,
        LogRedactor.emailPlaceholder,
        options: [.caseInsensitive]
    ),
    rule(
        #"\b[0-9a-fA-F]{32,}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\b(?=[A-Za-z0-9+/]*[A-Za-z])(?=[A-Za-z0-9+/]*[0-9])[A-Za-z0-9+/]{40,}={0,2}\b"#,
        LogRedactor.secretPlaceholder
    ),
    rule(
        #"\b(?=[A-Za-z0-9_-]*[A-Za-z])(?=[A-Za-z0-9_-]*[0-9])[A-Za-z0-9_-]{40,}\b"#,
        LogRedactor.secretPlaceholder
    ),
]

private func rule(
    _ pattern: String,
    _ template: String,
    options: NSRegularExpression.Options = []
) -> RedactionRule {
    do {
        let expression = try NSRegularExpression(pattern: pattern, options: options)
        return RedactionRule(expression: expression, template: template)
    } catch {
        preconditionFailure("Invalid log redaction pattern \(pattern): \(error)")
    }
}
