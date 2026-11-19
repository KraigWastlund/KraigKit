import Foundation
import SwiftUI

public struct WhatsNewItem: Identifiable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var detail: String
    /// SF Symbol name. Used when set, ahead of ``icon``.
    public var symbolName: String?
    /// App-supplied image. Shown when ``symbolName`` is nil.
    public var icon: Image?
    /// Tint for the symbol or image. Nil uses the What's New style tint, then the accent color.
    public var iconColor: Color?

    public init(
        id: String,
        title: String,
        detail: String = "",
        symbolName: String? = nil,
        icon: Image? = nil,
        iconColor: Color? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbolName = symbolName
        self.icon = icon
        self.iconColor = iconColor
    }
}

/// Why the app might show its own What's New screen.
/// ``shouldShow`` is true only for an upgrade. A fresh install and a downgrade stay hidden.
public enum WhatsNewOccasion: Sendable, Equatable {
    case firstInstall(version: String)
    case upgrade(from: String, to: String)
    case downgrade(from: String, to: String)
    case sameVersion(version: String)

    public var shouldShow: Bool {
        if case .upgrade = self { return true }
        return false
    }
}

public enum WhatsNewVersion {
    /// Compares dotted numeric versions. `1.2` and `1.2.0` are the same. `1.10` is after `1.9`.
    public static func compare(_ current: String, to previous: String) -> ComparisonResult {
        let left = components(current)
        let right = components(previous)
        let count = max(left.count, right.count)
        if count == 0 { return .orderedSame }
        for index in 0..<count {
            let order = compareComponent(
                index < left.count ? left[index] : "0",
                index < right.count ? right[index] : "0"
            )
            if order != .orderedSame { return order }
        }
        return .orderedSame
    }

    private static func components(_ version: String) -> [String] {
        version.split(separator: ".").map(String.init).filter { !$0.isEmpty }
    }

    private static func compareComponent(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if let left = Int(lhs), let right = Int(rhs) {
            if left == right { return .orderedSame }
            return left < right ? .orderedAscending : .orderedDescending
        }
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}

@MainActor
public protocol WhatsNewVersionStoring: AnyObject {
    func lastSeenVersion() -> String?
    func setLastSeenVersion(_ version: String?)
}

@MainActor
public final class MemoryWhatsNewStore: WhatsNewVersionStoring {
    public var version: String?

    public init(version: String? = nil) {
        self.version = version
    }

    public func lastSeenVersion() -> String? { version }

    public func setLastSeenVersion(_ version: String?) {
        self.version = version
    }
}

@MainActor
public final class UserDefaultsWhatsNewStore: WhatsNewVersionStoring {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults, key: String = "KraigWhatsNew.lastSeenVersion") {
        self.defaults = defaults
        self.key = key
    }

    public func lastSeenVersion() -> String? {
        defaults.string(forKey: key)
    }

    public func setLastSeenVersion(_ version: String?) {
        if let version, !version.isEmpty {
            defaults.set(version, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Decides whether the app should present the What's New screen it designed.
/// The kit stores the last version the app marked seen. It does not supply release notes.
@MainActor
public final class WhatsNewTracker {
    public let currentVersion: String
    private let store: any WhatsNewVersionStoring

    public init(store: any WhatsNewVersionStoring, currentVersion: String) {
        self.store = store
        self.currentVersion = currentVersion
    }

    public func peek() -> WhatsNewOccasion {
        let current = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return .sameVersion(version: current) }
        guard let seen = store.lastSeenVersion()?.trimmingCharacters(in: .whitespacesAndNewlines), !seen.isEmpty else {
            return .firstInstall(version: current)
        }
        switch WhatsNewVersion.compare(current, to: seen) {
        case .orderedAscending:
            return .downgrade(from: seen, to: current)
        case .orderedDescending:
            return .upgrade(from: seen, to: current)
        case .orderedSame:
            return .sameVersion(version: current)
        }
    }

    /// Records the current version so a later launch does not show What's New again.
    public func markSeen() {
        let current = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return }
        store.setLastSeenVersion(current)
    }
}
