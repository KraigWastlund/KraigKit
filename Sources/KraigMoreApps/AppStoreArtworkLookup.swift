import Foundation

/// Reads an App Store icon URL out of Apple's public lookup JSON.
enum AppStoreArtworkLookup {
    static let refreshInterval: TimeInterval = 60 * 60 * 24

    static func lookupURL(appStoreID: String) -> URL? {
        guard let id = numericID(appStoreID) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/lookup"
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url
    }

    /// `artworkUrl512`, then `artworkUrl100`. Only `https` URLs are returned.
    static func artworkURL(from data: Data) -> URL? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let results = root["results"] as? [[String: Any]] ?? []
        guard let first = results.first else { return nil }
        for key in ["artworkUrl512", "artworkUrl100"] {
            if let url = httpsURL(first[key] as? String) {
                return url
            }
        }
        return nil
    }

    /// True when the last successful fetch is missing or at least `maxAge` old.
    static func needsRefresh(fetchedAt: Date?, now: Date, maxAge: TimeInterval = refreshInterval) -> Bool {
        guard let fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) >= max(maxAge, 0)
    }

    static func looksLikeImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return true }
        if bytes.starts(with: [0x47, 0x49, 0x46, 0x38]) { return true }
        if bytes.count >= 12,
           bytes.starts(with: [0x52, 0x49, 0x46, 0x46]),
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return true
        }
        return false
    }

    static func numericID(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("id") {
            let rest = value.dropFirst(2)
            if !rest.isEmpty, rest.allSatisfy(\.isNumber) {
                value = String(rest)
            }
        }
        guard !value.isEmpty, value.allSatisfy(\.isNumber) else { return nil }
        return value
    }

    private static func httpsURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else {
            return nil
        }
        return url
    }
}
