import Foundation

/// Kit chrome and App Store genre names.
///
/// Each string is looked up in the host app's catalog first. An app overrides a key by defining the same key, such as "Open" or "Games", in its own string catalog. If that lookup is missing, the kit catalog is used.
public enum MoreAppsCopy {
    public static var openTitle: String {
        text("Open", fallbackKey: "Open", comment: "More Apps row button when the other app is installed.")
    }

    public static var viewTitle: String {
        text("View", fallbackKey: "View", comment: "More Apps row button when the other app is not installed.")
    }

    public static var moreApps: String {
        text("More Apps", fallbackKey: "More Apps", comment: "Title of the More Apps list and the Settings row.")
    }

    public static var otherApps: String {
        text("Other apps from Kraig", fallbackKey: "Other apps from Kraig", comment: "Subtitle on the Settings row that opens More Apps.")
    }

    public static var noOtherApps: String {
        text("No other apps", fallbackKey: "No other apps", comment: "Shown when every catalog app is the one that is running.")
    }

    public static var appStoreHint: String {
        text("App Store", fallbackKey: "App Store", comment: "VoiceOver hint for a More Apps row.")
    }

    /// Localized genre for a known `primaryGenreId`. Unknown ids return nil so the caller can use `primaryGenreName`.
    public static func genreName(id: Int) -> String? {
        switch id {
        case 6014:
            return text("Games", fallbackKey: "Games", comment: "App Store genre.")
        case 6010:
            return text("Navigation", fallbackKey: "Navigation", comment: "App Store genre.")
        case 6003:
            return text("Travel", fallbackKey: "Travel", comment: "App Store genre.")
        case 6004:
            return text("Sports", fallbackKey: "Sports", comment: "App Store genre.")
        case 6016:
            return text("Entertainment", fallbackKey: "Entertainment", comment: "App Store genre.")
        case 6002:
            return text("Utilities", fallbackKey: "Utilities", comment: "App Store genre.")
        case 6012:
            return text("Lifestyle", fallbackKey: "Lifestyle", comment: "App Store genre.")
        case 6013:
            return text("Health & Fitness", fallbackKey: "Health & Fitness", comment: "App Store genre.")
        case 6011:
            return text("Music", fallbackKey: "Music", comment: "App Store genre.")
        case 6007:
            return text("Productivity", fallbackKey: "Productivity", comment: "App Store genre.")
        default:
            return nil
        }
    }

    /// App catalog first. `fromApp` is used only when it is not the unchanged key.
    static func resolved(fromApp: String, key: String, fromModule: String) -> String {
        if fromApp != key {
            return fromApp
        }
        return fromModule
    }

    static func text(
        _ key: String.LocalizationValue,
        fallbackKey: String,
        comment: StaticString,
        appBundle: Bundle = .main,
        moduleBundle: Bundle = .module
    ) -> String {
        let fromApp = String(localized: key, bundle: appBundle, comment: comment)
        let fromModule = String(localized: key, bundle: moduleBundle, comment: comment)
        return resolved(fromApp: fromApp, key: fallbackKey, fromModule: fromModule)
    }
}
