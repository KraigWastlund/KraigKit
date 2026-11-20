import Foundation

/// Live App Store fields for one id. `found` is false when the lookup returned no results.
struct MoreAppsLiveMetadata: Codable, Equatable, Sendable {
    var found: Bool
    var name: String?
    var tagline: String?
    var averageUserRating: Double?
    var userRatingCount: Int?
    var primaryGenreId: Int?
    var primaryGenreName: String?
}

struct MoreAppsLoaded: Equatable, Sendable {
    var metadata: MoreAppsLiveMetadata
    var image: Data?
}

/// Looks up an App Store listing and keeps the record, plus its icon, for a day.
/// Memory is an `NSCache`. Disk is `Caches/KraigMoreApps/icons/<app id>.json` and `.img`.
actor MoreAppsMetadataLoader {
    static let shared = MoreAppsMetadataLoader()

    private let memory: NSCache<NSString, MoreAppsCacheBox>
    private let directory: URL
    private let now: @Sendable () -> Date
    private let maxAge: TimeInterval
    private let fetch: @Sendable (URL) async -> Data?

    init(
        session: URLSession = .shared,
        directory: URL? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        maxAge: TimeInterval = AppStoreArtworkLookup.refreshInterval,
        fetch: (@Sendable (URL) async -> Data?)? = nil
    ) {
        let cache = NSCache<NSString, MoreAppsCacheBox>()
        cache.countLimit = 32
        self.memory = cache
        self.directory = directory ?? Self.defaultDirectory()
        self.now = now
        self.maxAge = maxAge
        if let fetch {
            self.fetch = fetch
        } else {
            self.fetch = { url in
                await Self.sessionData(session, url: url)
            }
        }
    }

    /// Any cached record for this id and locale, including one past the refresh window. Does not hit the network.
    func cached(appStoreID: String, locale: MoreAppsLookupLocale = .device) -> MoreAppsLoaded? {
        guard let key = storageKey(appStoreID, locale: locale) else { return nil }
        return readLoaded(key)
    }

    func metadata(for appStoreID: String, locale: MoreAppsLookupLocale = .device) async -> MoreAppsLiveMetadata? {
        await load(appStoreID: appStoreID, locale: locale)?.metadata
    }

    func imageData(for appStoreID: String, locale: MoreAppsLookupLocale = .device) async -> Data? {
        await load(appStoreID: appStoreID, locale: locale)?.image
    }

    func load(appStoreID: String, locale: MoreAppsLookupLocale = .device) async -> MoreAppsLoaded? {
        guard let key = storageKey(appStoreID, locale: locale) else { return nil }
        if let stored = read(key),
           !AppStoreArtworkLookup.needsRefresh(fetchedAt: stored.fetchedAt, now: now(), maxAge: maxAge) {
            return MoreAppsLoaded(metadata: stored.metadata, image: stored.image)
        }
        guard let lookup = AppStoreArtworkLookup.lookupURL(
            appStoreID: appStoreID,
            country: locale.country,
            language: locale.language
        ) else { return readLoaded(key) }
        guard let payload = await fetch(lookup), let parsed = AppStoreArtworkLookup.record(from: payload) else {
            return readLoaded(key)
        }
        var image: Data?
        if parsed.found, let artwork = parsed.artworkURL {
            if let downloaded = await fetch(artwork), AppStoreArtworkLookup.looksLikeImage(downloaded) {
                image = downloaded
            }
        }
        let metadata = MoreAppsLiveMetadata(
            found: parsed.found,
            name: parsed.trackName,
            tagline: parsed.tagline,
            averageUserRating: parsed.averageUserRating,
            userRatingCount: parsed.userRatingCount,
            primaryGenreId: parsed.primaryGenreId,
            primaryGenreName: parsed.primaryGenreName
        )
        let stored = Stored(metadata: metadata, image: image, fetchedAt: now())
        write(stored, id: key)
        return MoreAppsLoaded(metadata: metadata, image: image)
    }

    private func storageKey(_ appStoreID: String, locale: MoreAppsLookupLocale) -> String? {
        AppStoreArtworkLookup.cacheKey(
            appStoreID: appStoreID,
            country: locale.country,
            language: locale.language
        )
    }

    private func readLoaded(_ id: String) -> MoreAppsLoaded? {
        guard let stored = read(id) else { return nil }
        return MoreAppsLoaded(metadata: stored.metadata, image: stored.image)
    }

    private func read(_ id: String) -> Stored? {
        let key = id as NSString
        if let box = memory.object(forKey: key) {
            return Stored(metadata: box.metadata, image: box.image, fetchedAt: box.fetchedAt)
        }
        guard let data = try? Data(contentsOf: jsonURL(id)),
              let disk = try? JSONDecoder().decode(MoreAppsDiskRecord.self, from: data) else {
            return nil
        }
        let image = try? Data(contentsOf: imageURL(id))
        let stored = Stored(
            metadata: disk.metadata,
            image: (image?.isEmpty == false) ? image : nil,
            fetchedAt: Date(timeIntervalSince1970: disk.fetchedAt)
        )
        memory.setObject(
            MoreAppsCacheBox(metadata: stored.metadata, image: stored.image, fetchedAt: stored.fetchedAt),
            forKey: key
        )
        return stored
    }

    private func write(_ stored: Stored, id: String) {
        memory.setObject(
            MoreAppsCacheBox(metadata: stored.metadata, image: stored.image, fetchedAt: stored.fetchedAt),
            forKey: id as NSString
        )
        let files = FileManager.default
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        let disk = MoreAppsDiskRecord(metadata: stored.metadata, fetchedAt: stored.fetchedAt)
        if let data = try? JSONEncoder().encode(disk) {
            try? data.write(to: jsonURL(id), options: .atomic)
        }
        if let image = stored.image, !image.isEmpty {
            try? image.write(to: imageURL(id), options: .atomic)
        } else {
            try? files.removeItem(at: imageURL(id))
        }
    }

    private func jsonURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).json")
    }

    private func imageURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).img")
    }

    private static func sessionData(_ session: URLSession, url: URL) async -> Data? {
        guard url.scheme?.lowercased() == "https" else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            guard !data.isEmpty else { return nil }
            return data
        } catch {
            return nil
        }
    }

    private static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("KraigMoreApps/icons", isDirectory: true)
    }

    private struct Stored {
        var metadata: MoreAppsLiveMetadata
        var image: Data?
        var fetchedAt: Date
    }
}

struct MoreAppsDiskRecord: Codable {
    var found: Bool
    var name: String?
    var tagline: String?
    var averageUserRating: Double?
    var userRatingCount: Int?
    var primaryGenreId: Int?
    var primaryGenreName: String?
    var fetchedAt: TimeInterval

    init(metadata: MoreAppsLiveMetadata, fetchedAt: Date) {
        found = metadata.found
        name = metadata.name
        tagline = metadata.tagline
        averageUserRating = metadata.averageUserRating
        userRatingCount = metadata.userRatingCount
        primaryGenreId = metadata.primaryGenreId
        primaryGenreName = metadata.primaryGenreName
        self.fetchedAt = fetchedAt.timeIntervalSince1970
    }

    var metadata: MoreAppsLiveMetadata {
        MoreAppsLiveMetadata(
            found: found,
            name: name,
            tagline: tagline,
            averageUserRating: averageUserRating,
            userRatingCount: userRatingCount,
            primaryGenreId: primaryGenreId,
            primaryGenreName: primaryGenreName
        )
    }
}

final class MoreAppsCacheBox: NSObject {
    let metadata: MoreAppsLiveMetadata
    let image: Data?
    let fetchedAt: Date

    init(metadata: MoreAppsLiveMetadata, image: Data?, fetchedAt: Date) {
        self.metadata = metadata
        self.image = image
        self.fetchedAt = fetchedAt
    }
}

@available(*, deprecated, renamed: "MoreAppsMetadataLoader", message: "Use MoreAppsMetadataLoader. imageData(for:) still returns the cached icon.")
typealias MoreAppsIconLoader = MoreAppsMetadataLoader
