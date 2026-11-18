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

    /// The part of the default `ct` after `share-`, such as `messages` or `instagram-stories`.
    public var campaignSlug: String {
        switch self {
        case .messages: "messages"
        case .instagramStories: "instagram-stories"
        case .facebookStories: "facebook-stories"
        case .tiktok: "tiktok"
        case .x: "x"
        case .threads: "threads"
        case .whatsApp: "whatsapp"
        case .mail: "mail"
        case .slack: "slack"
        case .photos: "photos"
        case .copy: "copy"
        case .other: "other"
        }
    }

    /// Default `ct`: `share-<destination>`.
    public var campaignToken: String {
        "share-\(campaignSlug)"
    }
}

/// How `ct` is chosen for one share.
///
/// The default is ``perDestination(prefix:)`` with prefix `share`, which keeps `ct=share-messages` and the other destination tokens.
/// ``exact(_:)`` uses one token for every destination, such as `settings_share`.
public enum ShareCampaign: Sendable, Equatable {
    case perDestination(prefix: String = "share")
    case exact(String)

    /// The `ct` value for `destination`, sanitized to 40 URL-safe characters.
    public func token(for destination: ShareDestination) -> String {
        switch self {
        case .perDestination(let prefix):
            return Self.prefixed(prefix, destination: destination)
        case .exact(let raw):
            return Self.sanitize(raw) ?? ShareCampaign.perDestination().token(for: destination)
        }
    }

    /// Letters, numbers, hyphen, and underscore. Empty input returns nil.
    public static func sanitize(_ raw: String) -> String? {
        let scalars = raw.unicodeScalars.filter { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_"
        }
        var value = String(String.UnicodeScalarView(scalars))
        while let first = value.first, first == "-" || first == "_" {
            value.removeFirst()
        }
        while let last = value.last, last == "-" || last == "_" {
            value.removeLast()
        }
        if value.count > 40 {
            value = String(value.prefix(40))
            while let last = value.last, last == "-" || last == "_" {
                value.removeLast()
            }
        }
        return value.isEmpty ? nil : value
    }

    private static func prefixed(_ prefix: String, destination: ShareDestination) -> String {
        let slug = destination.campaignSlug
        let cleanPrefix = sanitize(prefix) ?? "share"
        let room = 40 - slug.count - 1
        guard room > 0 else { return String(slug.prefix(40)) }
        var head = String(cleanPrefix.prefix(room))
        while let last = head.last, last == "-" || last == "_" {
            head.removeLast()
        }
        if head.isEmpty { head = "share" }
        return "\(head)-\(slug)"
    }
}

/// Builds the universal link and the App Store fallback. Every share uses one of these URLs.
public struct ShareLinkBuilder: Sendable, Equatable {
    public let config: ShareLinkConfig

    public init(config: ShareLinkConfig) {
        self.config = config
    }

    public func campaignToken(
        for destination: ShareDestination,
        campaign: ShareCampaign = .perDestination()
    ) -> String {
        campaign.token(for: destination)
    }

    /// Link that opens the app when it is installed. Nil when the host is missing or not a host.
    public func universalLink(
        path: String,
        destination: ShareDestination,
        campaign: ShareCampaign = .perDestination()
    ) -> URL? {
        guard let host = Self.sanitizedHost(config.universalLinkHost) else { return nil }
        var components = URLComponents()
        components.scheme = Self.sanitizedScheme(config.scheme)
        components.host = host
        let split = Self.split(path: path)
        components.path = split.path
        components.queryItems = Self.queryItems(
            existing: split.query,
            providerToken: config.providerToken,
            campaignToken: campaignToken(for: destination, campaign: campaign),
            includeStoreMarker: false
        )
        return components.url
    }

    /// `https://apps.apple.com/app/id<appId>` plus the same campaign items. Nil when the id is not numeric.
    public func appStoreFallback(
        destination: ShareDestination,
        campaign: ShareCampaign = .perDestination()
    ) -> URL? {
        guard let id = Self.numericAppStoreID(config.appStoreID) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "apps.apple.com"
        components.path = "/app/id\(id)"
        components.queryItems = Self.queryItems(
            existing: [],
            providerToken: config.providerToken,
            campaignToken: campaignToken(for: destination, campaign: campaign),
            includeStoreMarker: true
        )
        return components.url
    }

    /// Universal link when the host is usable, otherwise the App Store fallback.
    public func sharedURL(
        path: String,
        destination: ShareDestination,
        campaign: ShareCampaign = .perDestination()
    ) -> URL? {
        universalLink(path: path, destination: destination, campaign: campaign)
            ?? appStoreFallback(destination: destination, campaign: campaign)
    }

    /// `caption — link` for destinations that ignore link metadata. The link is omitted when it cannot be built.
    public func textFallback(
        caption: String,
        path: String,
        destination: ShareDestination,
        campaign: ShareCampaign = .perDestination()
    ) -> String {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = sharedURL(path: path, destination: destination, campaign: campaign) else { return trimmed }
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
        campaignToken: String,
        includeStoreMarker: Bool
    ) -> [URLQueryItem] {
        var items = existing
        let token = providerToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !token.isEmpty {
            items.append(URLQueryItem(name: "pt", value: token))
        }
        items.append(URLQueryItem(name: "ct", value: campaignToken))
        if includeStoreMarker {
            items.append(URLQueryItem(name: "mt", value: "8"))
        }
        return items
    }
}
