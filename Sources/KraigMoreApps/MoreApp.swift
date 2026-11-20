import Foundation
import KraigShare
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One of Kraig's apps, or an app an app adds to the list.
public struct MoreApp: Identifiable, Sendable, Equatable {
    public var name: String
    /// Numeric App Store id. A leading `id` is accepted.
    public var appStoreID: String
    public var bundleIdentifier: String
    /// Short name in the campaign token, such as `boing` in `boing-moreapps`.
    public var slug: String
    /// Opened with `universalLinksOnly` when set. Nil goes straight to the in-app store.
    public var universalLink: URL?
    public var tagline: String
    /// Image the app supplies. Shown ahead of ``iconAssetName`` and the App Store icon.
    public var icon: Image?
    /// Asset name in the app bundle, or an SF Symbol name. When this and ``icon`` are both empty, the row loads the App Store icon and shows a monogram until it arrives.
    public var iconAssetName: String?

    public var id: String { bundleIdentifier }

    public init(
        name: String,
        appStoreID: String,
        bundleIdentifier: String,
        slug: String,
        universalLink: URL? = nil,
        tagline: String = "",
        icon: Image? = nil,
        iconAssetName: String? = nil
    ) {
        self.name = name
        self.appStoreID = appStoreID
        self.bundleIdentifier = bundleIdentifier
        self.slug = slug
        self.universalLink = universalLink
        self.tagline = tagline
        self.icon = icon
        self.iconAssetName = iconAssetName
    }
}

/// Built-in catalog. Universal links stay nil until an app supplies one.
public enum MoreAppsCatalog {
    public static let lostInSpacey = MoreApp(
        name: "Lost in Spacey",
        appStoreID: "1061237934",
        bundleIdentifier: "com.ktw.spacey",
        slug: "spacey",
        tagline: "Get home before the void takes you."
    )

    public static let rideSpeed = MoreApp(
        name: "RideSpeed",
        appStoreID: "1507079238",
        bundleIdentifier: "com.v2kapps.motometer",
        slug: "ridespeed",
        tagline: "Speedometer, map and altimeter built for motorcyclists."
    )

    public static let boing = MoreApp(
        name: "Boing",
        appStoreID: "6450435508",
        bundleIdentifier: "com.ktw.boing",
        slug: "boing",
        tagline: "Bouncy fun from Kraig."
    )

    public static let builtIn: [MoreApp] = [lostInSpacey, rideSpeed, boing]

    /// Built-in apps, with `overrides` replacing the same bundle id, then `additional` apps.
    /// The hidden bundle id is dropped so the current app is not listed.
    public static func entries(
        overrides: [MoreApp] = [],
        additional: [MoreApp] = [],
        hiding bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [MoreApp] {
        var byID: [String: MoreApp] = [:]
        var order: [String] = []
        func include(_ app: MoreApp) {
            if byID[app.bundleIdentifier] == nil {
                order.append(app.bundleIdentifier)
            }
            byID[app.bundleIdentifier] = app
        }
        builtIn.forEach(include)
        overrides.forEach(include)
        additional.forEach(include)
        return order.compactMap { id in
            guard let app = byID[id] else { return nil }
            if let bundleIdentifier, app.bundleIdentifier == bundleIdentifier {
                return nil
            }
            return app
        }
    }

    /// Same list as ``entries(overrides:additional:hiding:)``, plus which fields the host replaced.
    static func listed(
        overrides: [MoreApp] = [],
        additional: [MoreApp] = [],
        hiding bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [MoreAppsListedApp] {
        var order = builtIn.map(\.bundleIdentifier)
        var items: [String: MoreAppsListedApp] = [:]
        for app in builtIn {
            items[app.bundleIdentifier] = listing(for: app, bundled: app, fromHost: false)
        }
        func apply(_ app: MoreApp) {
            if items[app.bundleIdentifier] == nil {
                order.append(app.bundleIdentifier)
            }
            let bundled = builtIn.first { $0.bundleIdentifier == app.bundleIdentifier }
            items[app.bundleIdentifier] = listing(for: app, bundled: bundled, fromHost: true)
        }
        overrides.forEach(apply)
        additional.forEach(apply)
        return order.compactMap { id in
            guard let item = items[id] else { return nil }
            if let bundleIdentifier, item.app.bundleIdentifier == bundleIdentifier {
                return nil
            }
            return item
        }
    }

    static func listing(for app: MoreApp, bundled: MoreApp?, fromHost: Bool) -> MoreAppsListedApp {
        let overrodeName: Bool
        let overrodeTagline: Bool
        if fromHost {
            if let bundled {
                overrodeName = !MoreAppsDisplay.sameText(app.name, bundled.name)
                overrodeTagline = !MoreAppsDisplay.sameText(app.tagline, bundled.tagline)
            } else {
                overrodeName = !app.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                overrodeTagline = !app.tagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        } else {
            overrodeName = false
            overrodeTagline = false
        }
        let iconName = app.iconAssetName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return MoreAppsListedApp(
            app: app,
            bundledName: bundled?.name ?? app.name,
            bundledTagline: bundled?.tagline ?? app.tagline,
            hostOverrodeName: overrodeName,
            hostOverrodeTagline: overrodeTagline,
            hostSuppliedIcon: app.icon != nil || !iconName.isEmpty
        )
    }
}

struct MoreAppsListedApp: Identifiable, Equatable {
    var app: MoreApp
    var bundledName: String
    var bundledTagline: String
    var hostOverrodeName: Bool
    var hostOverrodeTagline: Bool
    var hostSuppliedIcon: Bool

    var id: String { app.bundleIdentifier }
}

/// `ct` for a More Apps store view. `boing` becomes `boing-moreapps`.
public enum MoreAppsCampaign {
    public static func token(sourceSlug: String) -> String {
        let slug = ShareCampaign.sanitize(sourceSlug.lowercased()) ?? "app"
        return ShareCampaign.sanitize("\(slug)-moreapps") ?? "moreapps"
    }

    /// Uses `sourceSlug` when it is set. Otherwise the catalog entry for `sourceBundleIdentifier`, then the last bundle-id piece.
    /// Later catalog entries win, so an override replaces the built-in slug.
    public static func token(
        sourceBundleIdentifier: String,
        catalog: [MoreApp] = MoreAppsCatalog.builtIn,
        sourceSlug: String? = nil
    ) -> String {
        if let sourceSlug, ShareCampaign.sanitize(sourceSlug) != nil {
            return token(sourceSlug: sourceSlug)
        }
        if let match = catalog.last(where: { $0.bundleIdentifier == sourceBundleIdentifier }) {
            return token(sourceSlug: match.slug)
        }
        let tail = sourceBundleIdentifier.split(separator: ".").last.map(String.init) ?? "app"
        return token(sourceSlug: tail)
    }
}

struct MoreAppsStoreRequest: Equatable, Sendable {
    var appStoreID: String
    var campaignToken: String
    var providerToken: String?
    var webURL: URL

    /// Campaign items come from ``ShareLinkBuilder`` so `pt` and `ct` match a smart link.
    static func make(appStoreID: String, campaignToken: String, providerToken: String?) -> MoreAppsStoreRequest? {
        let trimmed = providerToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let provider = trimmed.isEmpty ? nil : trimmed
        let builder = ShareLinkBuilder(
            config: ShareLinkConfig(universalLinkHost: "", appStoreID: appStoreID, providerToken: provider)
        )
        guard let url = builder.appStoreFallback(destination: .other, campaign: .exact(campaignToken)) else {
            return nil
        }
        guard let id = itemID(from: url), let campaign = query("ct", url: url), !campaign.isEmpty else {
            return nil
        }
        return MoreAppsStoreRequest(
            appStoreID: id,
            campaignToken: campaign,
            providerToken: query("pt", url: url),
            webURL: url
        )
    }

    private static func itemID(from url: URL) -> String? {
        guard let last = url.path.split(separator: "/").last else { return nil }
        let value = String(last)
        guard value.lowercased().hasPrefix("id") else { return nil }
        let digits = String(value.dropFirst(2))
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return digits
    }

    private static func query(_ name: String, url: URL) -> String? {
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == name }?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

enum MoreAppsIconChoice: Equatable {
    case image
    case asset(String)
    case symbol(String)
    case monogram(String)
}

@MainActor
enum MoreAppsIcons {
    static func monogram(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    static func choice(for app: MoreApp) -> MoreAppsIconChoice {
        if app.icon != nil {
            return .image
        }
        return choice(assetName: app.iconAssetName, monogram: monogram(for: app.name))
    }

    /// True when the app did not pass an image or an asset name, so the row may use the App Store icon.
    static func usesStoreIcon(_ app: MoreApp) -> Bool {
        if app.icon != nil { return false }
        let name = app.iconAssetName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty
    }

    static func choice(assetName: String?, monogram: String = "?") -> MoreAppsIconChoice {
        let trimmed = assetName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return .monogram(monogram) }
        #if os(iOS)
        if UIImage(named: trimmed) != nil { return .asset(trimmed) }
        if UIImage(systemName: trimmed) != nil { return .symbol(trimmed) }
        #elseif os(macOS)
        if NSImage(named: trimmed) != nil { return .asset(trimmed) }
        if NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) != nil {
            return .symbol(trimmed)
        }
        #endif
        return .monogram(monogram)
    }
}

enum MoreAppsSelection {
    static func others(_ apps: [MoreApp], hiding bundleIdentifier: String?) -> [MoreApp] {
        apps.filter { app in
            guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return true }
            return app.bundleIdentifier != bundleIdentifier
        }
    }

    static func pick(from apps: [MoreApp], hiding bundleIdentifier: String?, index: (Int) -> Int) -> MoreApp? {
        let choices = others(apps, hiding: bundleIdentifier)
        guard !choices.isEmpty else { return nil }
        let count = choices.count
        let raw = index(count)
        let wrapped = raw % count
        let safe = wrapped >= 0 ? wrapped : wrapped + count
        return choices[safe]
    }
}
