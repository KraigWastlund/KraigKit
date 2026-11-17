import Foundation

/// Values the app owns. The kit does not hard-code an App Store id, a domain, or a provider token.
public struct ShareLinkConfig: Sendable, Equatable {
    public var scheme: String
    /// Universal-link host, such as `links.example.com`. No scheme and no path.
    public var universalLinkHost: String
    /// Numeric App Store id. A leading `id` is accepted and stripped.
    public var appStoreID: String
    /// App Store campaign provider token (`pt`). Pass nil until the app has one. It is not logged.
    public var providerToken: String?

    public init(
        universalLinkHost: String,
        appStoreID: String,
        providerToken: String? = nil,
        scheme: String = "https"
    ) {
        self.scheme = scheme
        self.universalLinkHost = universalLinkHost
        self.appStoreID = appStoreID
        self.providerToken = providerToken
    }
}

/// Where a share is going. `campaignToken` is the `ct` query item for that destination.
public enum ShareDestination: String, Sendable, Equatable, CaseIterable {
    case messages
    case instagramStories
    case facebookStories
    case tiktok
    case x
    case threads
    case whatsApp
    case mail
    case slack
    case photos
    case copy
    case other

    public var campaignToken: String {
        switch self {
        case .messages: "share-messages"
        case .instagramStories: "share-instagram-stories"
        case .facebookStories: "share-facebook-stories"
        case .tiktok: "share-tiktok"
        case .x: "share-x"
        case .threads: "share-threads"
        case .whatsApp: "share-whatsapp"
        case .mail: "share-mail"
        case .slack: "share-slack"
        case .photos: "share-photos"
        case .copy: "share-copy"
        case .other: "share-other"
        }
    }
}

/// Builds the universal link and the App Store fallback. Every share uses one of these URLs.
public struct ShareLinkBuilder: Sendable, Equatable {
    public let config: ShareLinkConfig

    public init(config: ShareLinkConfig) {
        self.config = config
    }

    public func campaignToken(for destination: ShareDestination) -> String {
        destination.campaignToken
    }

    /// Link that opens the app when it is installed. Nil when the host is missing or not a host.
    public func universalLink(path: String, destination: ShareDestination) -> URL? {
        guard let host = Self.sanitizedHost(config.universalLinkHost) else { return nil }
        var components = URLComponents()
        components.scheme = Self.sanitizedScheme(config.scheme)
        components.host = host
        let split = Self.split(path: path)
        components.path = split.path
        components.queryItems = Self.queryItems(
            existing: split.query,
            providerToken: config.providerToken,
            destination: destination,
            includeStoreMarker: false
        )
        return components.url
    }

    /// `https://apps.apple.com/app/id<appId>` plus the same campaign items. Nil when the id is not numeric.
    public func appStoreFallback(destination: ShareDestination) -> URL? {
        guard let id = Self.numericAppStoreID(config.appStoreID) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "apps.apple.com"
        components.path = "/app/id\(id)"
        components.queryItems = Self.queryItems(
            existing: [],
            providerToken: config.providerToken,
            destination: destination,
            includeStoreMarker: true
        )
        return components.url
    }

    /// Universal link when the host is usable, otherwise the App Store fallback.
    public func sharedURL(path: String, destination: ShareDestination) -> URL? {
        universalLink(path: path, destination: destination) ?? appStoreFallback(destination: destination)
    }

    /// `caption — link` for destinations that ignore link metadata. The link is omitted when it cannot be built.
    public func textFallback(caption: String, path: String, destination: ShareDestination) -> String {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = sharedURL(path: path, destination: destination) else { return trimmed }
        if trimmed.isEmpty { return url.absoluteString }
        return "\(trimmed) — \(url.absoluteString)"
    }

    static func sanitizedScheme(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value == "https" || value == "http" { return value }
        return "https"
    }

    static func sanitizedHost(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        // Userinfo and email-shaped values are not hosts. Reject them before a colon
        // split, which would otherwise keep the username (`user:pass@host` -> `user`).
        if trimmed.contains("@") || trimmed.contains(where: \.isWhitespace) {
            return nil
        }
        var value = trimmed
        if value.contains("://") {
            guard let host = URL(string: value)?.host, !host.isEmpty else { return nil }
            value = host
        }
        if let slash = value.firstIndex(of: "/") {
            value = String(value[..<slash])
        }
        if let colon = value.firstIndex(of: ":") {
            value = String(value[..<colon])
        }
        let host = value.lowercased()
        guard !host.isEmpty else { return nil }
        let isName = host.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-"
        }
        guard isName, !host.hasPrefix("."), !host.hasSuffix("."), !host.contains("..") else { return nil }
        return host
    }

    static func numericAppStoreID(_ raw: String) -> String? {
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

    static func split(path raw: String) -> (path: String, query: [URLQueryItem]) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: value), url.scheme != nil, let host = url.host, !host.isEmpty {
            value = url.path
            if let query = url.query, !query.isEmpty {
                value += "?\(query)"
            }
        }
        let parts = value.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var path = parts.isEmpty ? "" : String(parts[0])
        if path.isEmpty { path = "/" }
        if !path.hasPrefix("/") { path = "/" + path }
        var query: [URLQueryItem] = []
        if parts.count == 2 {
            let parsed = URLComponents(string: "https://example.com/?\(parts[1])")?.queryItems ?? []
            query = parsed.filter { item in
                let name = item.name.lowercased()
                return name != "pt" && name != "ct" && name != "mt"
            }
        }
        return (path, query)
    }

    static func queryItems(
        existing: [URLQueryItem],
        providerToken: String?,
        destination: ShareDestination,
        includeStoreMarker: Bool
    ) -> [URLQueryItem] {
        var items = existing
        let token = providerToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !token.isEmpty {
            items.append(URLQueryItem(name: "pt", value: token))
        }
        items.append(URLQueryItem(name: "ct", value: destination.campaignToken))
        if includeStoreMarker {
            items.append(URLQueryItem(name: "mt", value: "8"))
        }
        return items
    }
}
