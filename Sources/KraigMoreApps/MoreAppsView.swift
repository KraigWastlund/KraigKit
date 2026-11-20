import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Colors and fonts for ``MoreAppsView``. Nil uses the system color or font.
/// The kit owns padding, spacing, and row size.
public struct MoreAppsStyle: Equatable, Sendable {
    public var tint: Color?
    public var background: Color?
    public var foreground: Color?
    public var secondary: Color?
    public var rowBackground: Color?
    public var titleFont: Font?
    public var titleColor: Color?
    /// Kept so existing styles compile. ``subtitleFont`` is used first.
    public var taglineFont: Font?
    public var subtitleFont: Font?
    public var subtitleColor: Color?
    public var captionFont: Font?
    public var captionColor: Color?

    public init(
        tint: Color? = nil,
        background: Color? = nil,
        foreground: Color? = nil,
        secondary: Color? = nil,
        rowBackground: Color? = nil,
        titleFont: Font? = nil,
        taglineFont: Font? = nil,
        titleColor: Color? = nil,
        subtitleFont: Font? = nil,
        subtitleColor: Color? = nil,
        captionFont: Font? = nil,
        captionColor: Color? = nil
    ) {
        self.tint = tint
        self.background = background
        self.foreground = foreground
        self.secondary = secondary
        self.rowBackground = rowBackground
        self.titleFont = titleFont
        self.taglineFont = taglineFont
        self.titleColor = titleColor
        self.subtitleFont = subtitleFont
        self.subtitleColor = subtitleColor
        self.captionFont = captionFont
        self.captionColor = captionColor
    }

    public static let system = MoreAppsStyle()
}

private struct MoreAppsStyleKey: EnvironmentKey {
    static let defaultValue = MoreAppsStyle.system
}

extension EnvironmentValues {
    public var moreAppsStyle: MoreAppsStyle {
        get { self[MoreAppsStyleKey.self] }
        set { self[MoreAppsStyleKey.self] = newValue }
    }
}

extension View {
    /// Applies ``MoreAppsStyle`` to More Apps views in this view.
    public func moreAppsStyle(_ style: MoreAppsStyle) -> some View {
        environment(\.moreAppsStyle, style)
    }

    /// Presents an App Store banner for one other app while `isPresented` is true.
    /// The app is chosen from the catalog with the current bundle id removed.
    public func moreAppsOverlay(
        isPresented: Binding<Bool>,
        overrides: [MoreApp] = [],
        additional: [MoreApp] = [],
        sourceBundleIdentifier: String = Bundle.main.bundleIdentifier ?? "",
        sourceSlug: String? = nil,
        providerToken: String? = nil,
        chooseIndex: @escaping (Int) -> Int = { count in Int.random(in: 0..<count) }
    ) -> some View {
        let merged = MoreAppsCatalog.entries(overrides: overrides, additional: additional, hiding: nil)
        let token = MoreAppsCampaign.token(
            sourceBundleIdentifier: sourceBundleIdentifier,
            catalog: merged,
            sourceSlug: sourceSlug
        )
        return modifier(
            MoreAppsOverlayModifier(
                isPresented: isPresented,
                apps: merged,
                sourceBundleIdentifier: sourceBundleIdentifier,
                campaignToken: token,
                providerToken: providerToken,
                chooseIndex: chooseIndex
            )
        )
    }
}

/// Accessibility identifiers for More Apps. UI tests can look these up.
public enum MoreAppsAccessibility {
    public static let listIdentifier = "kraigkit.moreapps.list"
    public static let linkIdentifier = "kraigkit.moreapps.link"

    public static func rowIdentifier(_ bundleIdentifier: String) -> String {
        "kraigkit.moreapps.row.\(bundleIdentifier)"
    }
}

enum MoreAppsLayout {
    static let horizontalPadding: CGFloat = 24
    static let verticalPadding: CGFloat = 16
    static let rowSpacing: CGFloat = 12
    static let contentSpacing: CGFloat = 12
    static let iconSize: CGFloat = 60
    /// Continuous corner, about 22.37% of the icon, matching an iOS app icon.
    static let iconCornerFactor: CGFloat = 0.2237
    static let rowCornerRadius: CGFloat = 16

    static func iconCornerRadius(for side: CGFloat) -> CGFloat {
        side * iconCornerFactor
    }
}

/// The other-apps list. Padding and spacing are fixed. Put it in a NavigationLink or a Settings destination.
public struct MoreAppsView: View {
    @Environment(\.moreAppsStyle) private var environmentStyle
    @Environment(\.openURL) private var openURL
    @State private var storeRequest: MoreAppsStoreRequest?
    @State private var pendingOpen: PendingOpen?

    private let title: String
    private let apps: [MoreAppsListedApp]
    private let campaignToken: String
    private let providerToken: String?

    public init(
        overrides: [MoreApp] = [],
        additional: [MoreApp] = [],
        sourceBundleIdentifier: String = Bundle.main.bundleIdentifier ?? "",
        sourceSlug: String? = nil,
        providerToken: String? = nil,
        title: String = "More Apps"
    ) {
        let merged = MoreAppsCatalog.entries(overrides: overrides, additional: additional, hiding: nil)
        self.apps = MoreAppsCatalog.listed(overrides: overrides, additional: additional, hiding: nil)
            .filter { $0.app.bundleIdentifier != sourceBundleIdentifier }
        self.campaignToken = MoreAppsCampaign.token(
            sourceBundleIdentifier: sourceBundleIdentifier,
            catalog: merged,
            sourceSlug: sourceSlug
        )
        self.providerToken = providerToken
        self.title = title
    }

    /// `apps` replaces the built-in list. The source bundle id is still hidden.
    /// The campaign slug still checks the built-in catalog when this list does not include the source app.
    public init(
        apps: [MoreApp],
        sourceBundleIdentifier: String = Bundle.main.bundleIdentifier ?? "",
        sourceSlug: String? = nil,
        providerToken: String? = nil,
        title: String = "More Apps"
    ) {
        let merged = MoreAppsCatalog.builtIn + apps
        self.apps = apps.filter { $0.bundleIdentifier != sourceBundleIdentifier }.map { app in
            let bundled = MoreAppsCatalog.builtIn.first { $0.bundleIdentifier == app.bundleIdentifier }
            let fromHost = bundled == nil || app != bundled
            return MoreAppsCatalog.listing(for: app, bundled: bundled, fromHost: fromHost)
        }
        self.campaignToken = MoreAppsCampaign.token(
            sourceBundleIdentifier: sourceBundleIdentifier,
            catalog: merged,
            sourceSlug: sourceSlug
        )
        self.providerToken = providerToken
        self.title = title
    }

    public var body: some View {
        let style = environmentStyle
        ScrollView {
            VStack(spacing: MoreAppsLayout.rowSpacing) {
                if apps.isEmpty {
                    Text("No other apps")
                        .font(style.taglineFont ?? .subheadline)
                        .foregroundStyle(style.secondary ?? .secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(apps) { listed in
                        Button {
                            pendingOpen = PendingOpen(token: UUID(), app: listed.app)
                        } label: {
                            MoreAppsAppRow(listed: listed, style: style)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(MoreAppsAccessibility.rowIdentifier(listed.app.bundleIdentifier))
                    }
                }
            }
            .padding(.horizontal, MoreAppsLayout.horizontalPadding)
            .padding(.vertical, MoreAppsLayout.verticalPadding)
        }
        .accessibilityIdentifier(MoreAppsAccessibility.listIdentifier)
        .navigationTitle(title)
        .background(style.background ?? MoreAppsCanvas.background)
        .modifier(MoreAppsTint(color: style.tint))
        .background {
            #if os(iOS)
            MoreAppsStoreHost(request: $storeRequest)
            #endif
        }
        .task(id: pendingOpen?.token) {
            guard let pendingOpen else { return }
            await MoreAppsOpening.open(
                app: pendingOpen.app,
                campaignToken: campaignToken,
                providerToken: providerToken,
                openUniversalLink: { url in
                    await MoreAppsSystemOpen.openUniversalLink(url)
                },
                presentStore: { storeRequest = $0 },
                openWeb: { url in openURL(url) },
                prefersInAppStore: MoreAppsSystemOpen.prefersInAppStore
            )
        }
    }
}

private struct PendingOpen: Equatable {
    var token: UUID
    var app: MoreApp
}

/// A Settings row. It has no chevron and no padding, so a NavigationLink can wrap it.
public struct MoreAppsLinkRow: View {
    @Environment(\.moreAppsStyle) private var style
    private let title: String
    private let subtitle: String

    public init(title: String = "More Apps", subtitle: String = "Other apps from Kraig") {
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(style.titleFont ?? .body)
                .foregroundStyle(style.foreground ?? .primary)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(style.taglineFont ?? .caption)
                    .foregroundStyle(style.secondary ?? .secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(MoreAppsAccessibility.linkIdentifier)
    }
}

private struct MoreAppsAppRow: View {
    let listed: MoreAppsListedApp
    let style: MoreAppsStyle

    @ScaledMetric(relativeTo: .headline) private var iconSide = MoreAppsLayout.iconSize
    @State private var live: MoreAppsLiveMetadata?
    @State private var storeIcon: Image?
    @State private var placeholder = false
    @State private var actionTitle = "View"

    private var app: MoreApp { listed.app }
    private var accent: Color { style.tint ?? Color.accentColor }
    private var titleFont: Font { style.titleFont ?? .headline }
    private var subtitleFont: Font { style.subtitleFont ?? style.taglineFont ?? .subheadline }
    private var captionFont: Font { style.captionFont ?? .caption }
    private var titleColor: Color { style.titleColor ?? style.foreground ?? .primary }
    private var subtitleColor: Color { style.subtitleColor ?? style.secondary ?? .secondary }
    private var captionColor: Color { style.captionColor ?? style.secondary ?? .secondary }

    private var name: String {
        MoreAppsDisplay.preferred(
            listed.hostOverrodeName ? app.name : nil,
            live: live?.found == true ? live?.name : nil,
            bundled: listed.bundledName
        )
    }

    private var tagline: String {
        MoreAppsDisplay.preferred(
            listed.hostOverrodeTagline ? app.tagline : nil,
            live: live?.found == true ? live?.tagline : nil,
            bundled: listed.bundledTagline
        )
    }

    private var caption: String? {
        guard live?.found == true else { return nil }
        return MoreAppsDisplay.caption(genre: live?.primaryGenreName, rating: live?.averageUserRating)
    }

    private var accessibilityName: String {
        tagline.isEmpty ? name : "\(name), \(tagline)"
    }

    var body: some View {
        HStack(alignment: .center, spacing: MoreAppsLayout.contentSpacing) {
            iconTile
            VStack(alignment: .leading, spacing: 3) {
                if placeholder {
                    placeholderCopy
                } else {
                    Text(name)
                        .font(titleFont)
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !tagline.isEmpty {
                        Text(tagline)
                            .font(subtitleFont)
                            .foregroundStyle(subtitleColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let caption {
                        Text(caption)
                            .font(captionFont)
                            .foregroundStyle(captionColor)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text(actionTitle)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(accent, in: Capsule())
                .fixedSize()
        }
        .padding(MoreAppsLayout.contentSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            style.rowBackground ?? MoreAppsCanvas.row,
            in: RoundedRectangle(cornerRadius: MoreAppsLayout.rowCornerRadius, style: .continuous)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityHint("App Store")
        .task(id: app.appStoreID) {
            await load()
        }
    }

    private var placeholderCopy: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("App name")
                .font(titleFont)
                .frame(maxWidth: 140, alignment: .leading)
            Text("Short description of the app")
                .font(subtitleFont)
                .frame(maxWidth: 200, alignment: .leading)
            Text("Genre")
                .font(captionFont)
                .frame(maxWidth: 72, alignment: .leading)
        }
        .redacted(reason: .placeholder)
        .modifier(MoreAppsShimmer())
    }

    private var iconTile: some View {
        let radius = MoreAppsLayout.iconCornerRadius(for: iconSide)
        return iconContent
            .frame(width: iconSide, height: iconSide)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
            }
            .shadow(color: Color.black.opacity(0.16), radius: 6, x: 0, y: 2)
            .accessibilityHidden(true)
            .animation(.easeInOut(duration: 0.35), value: storeIcon != nil)
    }

    @ViewBuilder
    private var iconContent: some View {
        if listed.hostSuppliedIcon {
            suppliedIcon
        } else if let storeIcon {
            storeIcon.resizable().scaledToFill()
        } else {
            monogram
        }
    }

    @ViewBuilder
    private var suppliedIcon: some View {
        switch MoreAppsIcons.choice(for: app) {
        case .image:
            if let icon = app.icon {
                icon.resizable().scaledToFit()
            }
        case .asset(let asset):
            Image(asset).resizable().scaledToFit()
        case .symbol(let symbol):
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(accent.opacity(0.15))
        case .monogram:
            monogram
        }
    }

    private var monogram: some View {
        Text(MoreAppsIcons.monogram(for: name))
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [accent, accent.opacity(0.62)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }

    private func load() async {
        let id = app.appStoreID
        actionTitle = MoreAppsActionTitle.current(universalLink: app.universalLink)
        let warm = await MoreAppsMetadataLoader.shared.cached(appStoreID: id)
        if warm == nil {
            placeholder = true
        } else {
            apply(warm)
        }
        let loaded = await MoreAppsMetadataLoader.shared.load(appStoreID: id)
        placeholder = false
        apply(loaded)
    }

    private func apply(_ loaded: MoreAppsLoaded?) {
        guard let loaded else { return }
        live = loaded.metadata
        guard !listed.hostSuppliedIcon, let data = loaded.image else { return }
        if let image = MoreAppsPlatformImage.image(from: data) {
            storeIcon = image
        }
    }
}

private struct MoreAppsShimmer: ViewModifier {
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.4 : 0.9)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}

@MainActor
private enum MoreAppsActionTitle {
    static func current(universalLink: URL?) -> String {
        #if os(iOS)
        MoreAppsDisplay.actionTitle(universalLink: universalLink) { url in
            UIApplication.shared.canOpenURL(url)
        }
        #else
        MoreAppsDisplay.actionTitle(universalLink: universalLink) { _ in false }
        #endif
    }
}

@MainActor
private enum MoreAppsPlatformImage {
    static func image(from data: Data) -> Image? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #elseif os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
        #else
        return nil
        #endif
    }
}

private struct MoreAppsTint: ViewModifier {
    let color: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if let color {
            content.tint(color)
        } else {
            content
        }
    }
}

private enum MoreAppsCanvas {
    static var background: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var row: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

private struct MoreAppsOverlayModifier: ViewModifier {
    @Binding var isPresented: Bool
    let apps: [MoreApp]
    let sourceBundleIdentifier: String
    let campaignToken: String
    let providerToken: String?
    let chooseIndex: (Int) -> Int

    func body(content: Content) -> some View {
        content
            .onAppear {
                if isPresented {
                    sync(true)
                }
            }
            .onChange(of: isPresented) { _, show in
                sync(show)
            }
    }

    private func sync(_ show: Bool) {
        #if os(iOS)
        if show {
            guard let app = MoreAppsSelection.pick(
                from: apps,
                hiding: sourceBundleIdentifier,
                index: chooseIndex
            ) else {
                return
            }
            MoreAppsOverlayPresenter.onUserDismiss = {
                isPresented = false
            }
            MoreAppsOverlayPresenter.present(
                app: app,
                campaignToken: campaignToken,
                providerToken: providerToken
            )
        } else {
            MoreAppsOverlayPresenter.onUserDismiss = nil
            MoreAppsOverlayPresenter.dismiss()
        }
        #else
        _ = (show, apps, sourceBundleIdentifier, campaignToken, providerToken, chooseIndex)
        #endif
    }
}
