import Foundation

/// Reads an App Store icon URL out of Apple's public lookup JSON.
enum AppStoreArtworkLookup {
    static let refreshInterval: TimeInterval = 60 * 60 * 24

    static func lookupURL(appStoreID: String, country: String, language: String) -> URL? {
        guard let id = numericID(appStoreID) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/lookup"
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "country", value: countryCode(country, locale: Locale(identifier: "en_US"))),
            URLQueryItem(name: "lang", value: languageCode(language, locale: Locale(identifier: "en_US"))),
        ]
        return components.url
    }

    /// Disk and memory key. A locale change does not reuse another country's record.
    static func cacheKey(appStoreID: String, country: String, language: String) -> String? {
        guard let id = numericID(appStoreID) else { return nil }
        let country = countryCode(country, locale: Locale(identifier: "en_US"))
        let language = languageCode(language, locale: Locale(identifier: "en_US"))
        return "\(id)-\(country)-\(language)"
    }

    static func countryCode(_ raw: String?, locale: Locale) -> String {
        let candidate = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let region = (candidate?.isEmpty == false ? candidate : nil)
            ?? locale.region?.identifier
            ?? locale.language.region?.identifier
        let letters = (region ?? "").lowercased().filter(\.isLetter)
        if letters.count == 2 { return String(letters) }
        return "us"
    }

    static func languageCode(_ raw: String?, locale: Locale) -> String {
        if let raw {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let cleaned = sanitizeLanguage(trimmed)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        let code = locale.language.languageCode?.identifier.lowercased() ?? "en"
        let region = countryCode(nil, locale: locale)
        let combined = sanitizeLanguage("\(code)_\(region)")
        return combined.isEmpty ? "en_us" : combined
    }

    private static func sanitizeLanguage(_ raw: String) -> String {
        let lowered = raw.lowercased().replacingOccurrences(of: "-", with: "_")
        let cleaned = lowered.filter { $0.isLetter || $0 == "_" }
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed
    }

    /// `artworkUrl512`, then `artworkUrl100`. Only `https` URLs are returned.
    static func artworkURL(from data: Data) -> URL? {
        record(from: data)?.artworkURL
    }

    /// One lookup payload. A `resultCount` of 0 is a record with `found == false`, not a failure.
    static func record(from data: Data) -> AppStoreLookupRecord? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard root["results"] != nil || root["resultCount"] != nil else { return nil }
        let results = root["results"] as? [[String: Any]] ?? []
        let count = integer(from: root["resultCount"]) ?? results.count
        guard count > 0, let first = results.first else {
            return AppStoreLookupRecord(found: false, trackName: nil, tagline: nil, artworkURL: nil, averageUserRating: nil, userRatingCount: nil, primaryGenreId: nil, primaryGenreName: nil)
        }
        let about = first["description"] as? String ?? ""
        let short = tagline(from: about)
        return AppStoreLookupRecord(
            found: true,
            trackName: nonEmpty(first["trackName"] as? String),
            tagline: short.isEmpty ? nil : short,
            artworkURL: artworkURL(in: first),
            averageUserRating: double(from: first["averageUserRating"]),
            userRatingCount: integer(from: first["userRatingCount"]),
            primaryGenreId: integer(from: first["primaryGenreId"]),
            primaryGenreName: nonEmpty(first["primaryGenreName"] as? String)
        )
    }

    /// First sentence of the first line, then at most `limit` characters on a word boundary.
    static func tagline(from description: String, limit: Int = 90) -> String {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let firstLine = trimmed.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        return clip(firstSentence(in: firstLine), limit: limit)
    }

    static func firstSentence(in text: String) -> String {
        let endings = Set<Character>([".", "!", "?"])
        var index = text.startIndex
        while index < text.endIndex {
            if endings.contains(text[index]) {
                let next = text.index(after: index)
                if next == text.endIndex || text[next].isWhitespace {
                    return String(text[..<next]).trimmingCharacters(in: .whitespaces)
                }
            }
            index = text.index(after: index)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func clip(_ text: String, limit: Int) -> String {
        guard text.count > limit, limit > 0 else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        let prefix = text[..<end]
        if let space = prefix.lastIndex(of: " "), space > text.startIndex {
            let word = text[..<space].trimmingCharacters(in: .whitespacesAndNewlines)
            if !word.isEmpty { return word + "…" }
        }
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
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

    private static func artworkURL(in item: [String: Any]) -> URL? {
        for key in ["artworkUrl512", "artworkUrl100"] {
            if let url = httpsURL(item[key] as? String) {
                return url
            }
        }
        return nil
    }

    private static func double(from value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let number = value as? Int { return Double(number) }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    private static func integer(from value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private static func nonEmpty(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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

struct AppStoreLookupRecord: Equatable, Sendable {
    var found: Bool
    var trackName: String?
    var tagline: String?
    var artworkURL: URL?
    var averageUserRating: Double?
    var userRatingCount: Int?
    var primaryGenreId: Int?
    var primaryGenreName: String?
}
