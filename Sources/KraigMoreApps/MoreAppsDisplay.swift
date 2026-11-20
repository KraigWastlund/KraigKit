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

    /// `Games · ★ 4.8`. Empty when neither piece is present.
    static func caption(genre: String?, rating: Double?) -> String? {
        var parts: [String] = []
        if let genre {
            let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        if let rating, rating > 0 {
            let formatted = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rating)
            parts.append("★ \(formatted)")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    static func actionTitle(universalLink: URL?, canOpen: (URL) -> Bool) -> String {
        guard let universalLink, canOpen(universalLink) else { return "View" }
        return "Open"
    }
}
