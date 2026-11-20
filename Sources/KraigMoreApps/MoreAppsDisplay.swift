import Foundation

/// Text chosen for one row field. Host text wins, then the live store, then the bundled catalog.
enum MoreAppsDisplay {
    static func preferred(_ hostOverride: String?, live: String?, bundled: String) -> String {
        if let hostOverride {
            let trimmed = hostOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let live {
            let trimmed = live.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return bundled
    }

    static func sameText(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines) == rhs.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Genre, then stars when the store sent both a rating and a count of at least 1.
    static func caption(genre: String?, rating: Double?, ratingCount: Int?) -> String? {
        var parts: [String] = []
        if let genre {
            let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        if let rating, let ratingCount, ratingCount >= 1 {
            let formatted = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rating)
            parts.append("★ \(formatted)")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    static func genreCaption(id: Int?, fallbackName: String?, rating: Double?, ratingCount: Int?) -> String? {
        let localized = id.flatMap(MoreAppsCopy.genreName(id:))
        let name = localized ?? fallbackName
        return caption(genre: name, rating: rating, ratingCount: ratingCount)
    }

    static func actionTitle(
        universalLink: URL?,
        canOpen: (URL) -> Bool,
        openTitle: String = "Open",
        viewTitle: String = "View"
    ) -> String {
        guard let universalLink, canOpen(universalLink) else { return viewTitle }
        return openTitle
    }
}

/// Where a row opens the App Store when the other app is not installed.
public enum MoreAppsPresentation: String, Sendable, Equatable {
    /// `https://apps.apple.com/app/id…` in the App Store app. No in-app close button.
    case appStoreApp
    /// `SKStoreProductViewController` inside the host app.
    case storeSheet
}

/// Country and language sent to the iTunes lookup. Included in the cache key.
public struct MoreAppsLookupLocale: Sendable, Equatable {
    public var country: String
    public var language: String

    public init(country: String? = nil, language: String? = nil, locale: Locale = .current) {
        self.country = AppStoreArtworkLookup.countryCode(country, locale: locale)
        self.language = AppStoreArtworkLookup.languageCode(language, locale: locale)
    }

    public static var device: MoreAppsLookupLocale { MoreAppsLookupLocale() }
}
