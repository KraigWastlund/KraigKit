import Foundation

/// Downloads an App Store icon and keeps it for a day.
/// Memory is an `NSCache`. Disk is `Caches/KraigMoreApps/icons/<app id>`.
actor MoreAppsIconLoader {
    static let shared = MoreAppsIconLoader()

    private let memory: NSCache<NSString, MoreAppsIconBytes>
    private let session: URLSession
    private let directory: URL
    private let now: @Sendable () -> Date
    private let maxAge: TimeInterval

    init(
        session: URLSession = .shared,
        directory: URL? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        maxAge: TimeInterval = AppStoreArtworkLookup.refreshInterval
    ) {
        let cache = NSCache<NSString, MoreAppsIconBytes>()
        cache.countLimit = 32
        self.memory = cache
        self.session = session
        self.directory = directory ?? Self.defaultDirectory()
        self.now = now
        self.maxAge = maxAge
    }

    func imageData(for appStoreID: String) async -> Data? {
        guard let id = AppStoreArtworkLookup.numericID(appStoreID) else { return nil }
        if !AppStoreArtworkLookup.needsRefresh(fetchedAt: fetchedAt(id), now: now(), maxAge: maxAge),
           let cached = cachedData(id) {
            return cached
        }
        if let fresh = await fetch(id) {
            store(fresh, id: id, at: now())
            return fresh
        }
        return cachedData(id)
    }

    private func fetch(_ id: String) async -> Data? {
        guard let lookup = AppStoreArtworkLookup.lookupURL(appStoreID: id) else { return nil }
        guard let lookupBody = await body(from: lookup) else { return nil }
        guard let artwork = AppStoreArtworkLookup.artworkURL(from: lookupBody) else { return nil }
        guard let image = await body(from: artwork), AppStoreArtworkLookup.looksLikeImage(image) else { return nil }
        return image
    }

    private func body(from url: URL) async -> Data? {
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

    private func cachedData(_ id: String) -> Data? {
        let key = id as NSString
        if let data = memory.object(forKey: key)?.data, !data.isEmpty {
            return data
        }
        guard let data = try? Data(contentsOf: imageURL(id)), !data.isEmpty else { return nil }
        memory.setObject(MoreAppsIconBytes(data), forKey: key)
        return data
    }

    private func store(_ data: Data, id: String, at date: Date) {
        memory.setObject(MoreAppsIconBytes(data), forKey: id as NSString)
        let files = FileManager.default
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: imageURL(id), options: .atomic)
        let stamp = Data(String(date.timeIntervalSince1970).utf8)
        try? stamp.write(to: stampURL(id), options: .atomic)
    }

    private func fetchedAt(_ id: String) -> Date? {
        guard let text = try? String(contentsOf: stampURL(id), encoding: .utf8) else { return nil }
        guard let interval = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    private func imageURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).img")
    }

    private func stampURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).stamp")
    }

    private static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("KraigMoreApps/icons", isDirectory: true)
    }
}

final class MoreAppsIconBytes: NSObject {
    let data: Data

    init(_ data: Data) {
        self.data = data
    }
}
