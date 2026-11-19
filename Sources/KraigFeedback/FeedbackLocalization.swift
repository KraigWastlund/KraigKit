import Foundation

/// Looks up feedback copy in the app bundle first, then in this module's string catalog.
/// An app overrides a string by putting the same key in its own catalog. The key for the
/// failure line is `Error code: %@`.
enum FeedbackLocalization {
    private static let missing = "\u{0}"

    static func string(
        _ key: String,
        default defaultValue: String,
        comment: StaticString,
        appBundle: Bundle = .main,
        moduleBundle: Bundle = .module
    ) -> String {
        let fromApp = appBundle.localizedString(forKey: key, value: missing, table: nil)
        if fromApp != missing {
            return fromApp
        }
        return String(
            localized: String.LocalizationValue(stringLiteral: key),
            defaultValue: String.LocalizationValue(stringLiteral: defaultValue),
            bundle: moduleBundle,
            comment: comment
        )
    }

    /// `argument` is inserted in place of `%@`. It is not passed through `String(format:)`,
    /// so a `%` in a domain cannot be read as a format specifier.
    static func format(
        _ key: String,
        default defaultFormat: String,
        comment: StaticString,
        _ argument: String,
        appBundle: Bundle = .main,
        moduleBundle: Bundle = .module
    ) -> String {
        let template = string(
            key,
            default: defaultFormat,
            comment: comment,
            appBundle: appBundle,
            moduleBundle: moduleBundle
        )
        return template.replacingOccurrences(of: "%@", with: argument)
    }
}
