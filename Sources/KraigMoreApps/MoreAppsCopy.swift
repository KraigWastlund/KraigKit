import Foundation

/// Kit chrome. The string catalog is English. A host app overrides a key by using the same text in its own catalog, or by setting ``MoreAppsStyle/openTitle`` and ``MoreAppsStyle/viewTitle``.
public enum MoreAppsCopy {
    public static var openTitle: String {
        String(localized: "Open", bundle: .module, comment: "More Apps row button when the other app is installed.")
    }

    public static var viewTitle: String {
        String(localized: "View", bundle: .module, comment: "More Apps row button when the other app is not installed.")
    }

    public static var moreApps: String {
        String(localized: "More Apps", bundle: .module, comment: "Title of the More Apps list and the Settings row.")
    }

    public static var otherApps: String {
        String(localized: "Other apps from Kraig", bundle: .module, comment: "Subtitle on the Settings row that opens More Apps.")
    }

    public static var noOtherApps: String {
        String(localized: "No other apps", bundle: .module, comment: "Shown when every catalog app is the one that is running.")
    }

    public static var appStoreHint: String {
        String(localized: "App Store", bundle: .module, comment: "VoiceOver hint for a More Apps row.")
    }
}
