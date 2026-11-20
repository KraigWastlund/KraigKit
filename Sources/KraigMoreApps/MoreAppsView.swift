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
    public var taglineFont: Font?

    public init(
        tint: Color? = nil,
        background: Color? = nil,
        foreground: Color? = nil,
        secondary: Color? = nil,
        rowBackground: Color? = nil,
        titleFont: Font? = nil,
        taglineFont: Font? = nil
    ) {
        self.tint = tint
        self.background = background
        self.foreground = foreground
        self.secondary = secondary
        self.rowBackground = rowBackground
        self.titleFont = titleFont
        self.taglineFont = taglineFont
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
    static let iconSize: CGFloat = 48
    static let rowCornerRadius: CGFloat = 12
    static let iconCornerRadius: CGFloat = 10
}

/// The other-apps list. Padding and spacing are fixed. Put it in a NavigationLink or a Settings destination.
public struct MoreAppsView: View {
    @Environment(\.moreAppsStyle) private var environmentStyle
    @Environment(\.openURL) private var openURL
    @State private var storeRequest: MoreAppsStoreRequest?
    @State private var pendingOpen: PendingOpen?

    private let title: String
    private let apps: [MoreApp]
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
        self.apps = merged.filter { $0.bundleIdentifier != sourceBundleIdentifier }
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
        self.apps = apps.filter { $0.bundleIdentifier != sourceBundleIdentifier }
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
                    ForEach(apps) { app in
                        Button {
                            pendingOpen = PendingOpen(token: UUID(), app: app)
                        } label: {
                            MoreAppsAppRow(app: app, style: style)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(MoreAppsAccessibility.rowIdentifier(app.bundleIdentifier))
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
    let app: MoreApp
    let style: MoreAppsStyle

    var body: some View {
        HStack(spacing: MoreAppsLayout.contentSpacing) {
            MoreAppsIconView(app: app, style: style)
                .frame(width: MoreAppsLayout.iconSize, height: MoreAppsLayout.iconSize)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(style.titleFont ?? .body.weight(.semibold))
                    .foregroundStyle(style.foreground ?? .primary)
                    .multilineTextAlignment(.leading)
                if !app.tagline.isEmpty {
                    Text(app.tagline)
                        .font(style.taglineFont ?? .subheadline)
                        .foregroundStyle(style.secondary ?? .secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(MoreAppsLayout.contentSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            style.rowBackground ?? MoreAppsCanvas.row,
            in: RoundedRectangle(cornerRadius: MoreAppsLayout.rowCornerRadius)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(app.tagline.isEmpty ? app.name : "\(app.name), \(app.tagline)")
    }
}

private struct MoreAppsIconView: View {
    let app: MoreApp
    let style: MoreAppsStyle
    @State private var storeIcon: Image?

    var body: some View {
        let tint = style.tint ?? Color.accentColor
        Group {
            switch MoreAppsIcons.choice(for: app) {
            case .image:
                if let icon = app.icon {
                    icon.resizable().scaledToFit()
                }
            case .asset(let name):
                Image(name).resizable().scaledToFit()
            case .symbol(let name):
                Image(systemName: name)
                    .font(.title2)
                    .foregroundStyle(tint)
            case .monogram(let letter):
                if let storeIcon {
                    storeIcon
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(letter)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(style.tint?.opacity(0.15) ?? Color.accentColor.opacity(0.15))
                }
            }
        }
        .frame(width: MoreAppsLayout.iconSize, height: MoreAppsLayout.iconSize)
        .clipShape(RoundedRectangle(cornerRadius: MoreAppsLayout.iconCornerRadius))
        .accessibilityHidden(true)
        .task(id: app.appStoreID) {
            guard MoreAppsIcons.usesStoreIcon(app) else { return }
            let id = app.appStoreID
            guard let data = await MoreAppsIconLoader.shared.imageData(for: id) else { return }
            storeIcon = MoreAppsPlatformImage.image(from: data)
        }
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
