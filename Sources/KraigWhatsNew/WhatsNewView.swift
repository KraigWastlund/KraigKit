import SwiftUI

/// Colors the app can apply to ``WhatsNewView``. Nil uses the system color.
/// The kit does not choose an app's tint or background.
public struct WhatsNewStyle: Equatable, Sendable {
    public var tint: Color?
    /// Sheet background. Nil keeps the system sheet.
    public var background: Color?
    public var foreground: Color?
    public var secondary: Color?
    /// Row or card fill. Nil uses ``background`` when that is set, otherwise the system row.
    public var rowBackground: Color?
    /// Width reserved for an item icon so titles line up. Used when any item has an icon.
    public var iconWidth: CGFloat
    /// Font for ``WhatsNewView``'s version badge. Nil uses a caption.
    public var versionBadgeFont: Font?
    /// Badge text color. Nil uses ``secondary``.
    public var versionBadgeForeground: Color?
    /// Capsule fill behind the badge. Nil draws no capsule.
    public var versionBadgeBackground: Color?

    public init(
        tint: Color? = nil,
        background: Color? = nil,
        foreground: Color? = nil,
        secondary: Color? = nil,
        rowBackground: Color? = nil,
        iconWidth: CGFloat = 28,
        versionBadgeFont: Font? = nil,
        versionBadgeForeground: Color? = nil,
        versionBadgeBackground: Color? = nil
    ) {
        self.tint = tint
        self.background = background
        self.foreground = foreground
        self.secondary = secondary
        self.rowBackground = rowBackground
        self.iconWidth = iconWidth
        self.versionBadgeFont = versionBadgeFont
        self.versionBadgeForeground = versionBadgeForeground
        self.versionBadgeBackground = versionBadgeBackground
    }

    public static let system = WhatsNewStyle()
}

private struct WhatsNewStyleKey: EnvironmentKey {
    static let defaultValue = WhatsNewStyle.system
}

extension EnvironmentValues {
    public var whatsNewStyle: WhatsNewStyle {
        get { self[WhatsNewStyleKey.self] }
        set { self[WhatsNewStyleKey.self] = newValue }
    }
}

extension View {
    /// Applies ``WhatsNewStyle`` to What's New sheets in this view.
    public func whatsNewStyle(_ style: WhatsNewStyle) -> some View {
        environment(\.whatsNewStyle, style)
    }
}

/// A plain list of the items the app supplied. There is no theme, artwork, or product copy
/// beyond the title the app passes in.
/// Presented as a sheet, it shows the grab bar and dismisses by dragging. There is no Done, Cancel, or Close button.
/// `onDismiss` runs when the view disappears.
public struct WhatsNewView: View {
    @Environment(\.whatsNewStyle) private var style
    @State private var reportedDismiss = false
    private let title: String
    private let items: [WhatsNewItem]
    private let versionBadge: String?
    let showsCustomHeader: Bool
    private let header: AnyView
    private let onDismiss: () -> Void

    /// `dismissTitle` is accepted so existing callers still compile. It is not shown.
    /// The sheet dismisses by dragging.
    public init(
        title: String = "What's New",
        items: [WhatsNewItem],
        dismissTitle: String = "Done",
        versionBadge: String? = nil,
        onDismiss: @escaping () -> Void = {}
    ) {
        self.title = title
        self.items = items
        self.versionBadge = versionBadge
        self.onDismiss = onDismiss
        self.showsCustomHeader = false
        self.header = AnyView(EmptyView())
        _ = dismissTitle
    }

    public init<Header: View>(
        title: String = "What's New",
        items: [WhatsNewItem],
        dismissTitle: String = "Done",
        versionBadge: String? = nil,
        onDismiss: @escaping () -> Void = {},
        @ViewBuilder header: () -> Header
    ) {
        self.title = title
        self.items = items
        self.versionBadge = versionBadge
        self.onDismiss = onDismiss
        self.showsCustomHeader = true
        self.header = AnyView(header())
        _ = dismissTitle
    }

    public var body: some View {
        NavigationStack {
            List {
                if showsCustomHeader || versionBadge != nil {
                    Section {
                        rows
                    } header: {
                        VStack(alignment: .leading, spacing: 8) {
                            if showsCustomHeader {
                                header
                            }
                            if let versionBadge {
                                Text(versionBadge)
                                    .font(style.versionBadgeFont ?? .caption.weight(.semibold))
                                    .foregroundStyle(style.versionBadgeForeground ?? style.secondary ?? .secondary)
                                    .padding(.horizontal, style.versionBadgeBackground == nil ? 0 : 8)
                                    .padding(.vertical, style.versionBadgeBackground == nil ? 0 : 2)
                                    .background {
                                        if let capsule = style.versionBadgeBackground {
                                            Capsule().fill(capsule)
                                        }
                                    }
                            }
                        }
                    }
                } else {
                    rows
                }
            }
            .modifier(WhatsNewListBackground(color: Self.hidesSystemScrollBackground(style) ? style.background : nil))
            .navigationTitle(title)
        }
        .presentationDragIndicator(.visible)
        .modifier(OptionalTint(color: style.tint))
        .modifier(OptionalSheetBackground(color: style.background))
        .onDisappear {
            guard !reportedDismiss else { return }
            reportedDismiss = true
            onDismiss()
        }
    }

    private var rows: some View {
        ForEach(items) { item in
            HStack(alignment: .top, spacing: 12) {
                itemIcon(item)
                    .frame(width: reservesIconColumn ? style.iconWidth : nil, alignment: .center)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .foregroundStyle(style.foreground ?? .primary)
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .font(.subheadline)
                            .foregroundStyle(style.secondary ?? .secondary)
                    }
                }
            }
            .modifier(OptionalRowBackground(color: Self.rowBackground(for: style)))
        }
    }

    static func hidesSystemScrollBackground(_ style: WhatsNewStyle) -> Bool {
        style.background != nil
    }

    /// Nil keeps the system row. A row color wins; otherwise a sheet background still fills the row, as before.
    static func rowBackground(for style: WhatsNewStyle) -> Color? {
        style.rowBackground ?? style.background
    }

    private var reservesIconColumn: Bool {
        items.contains { $0.symbolName != nil || $0.icon != nil }
    }

    @ViewBuilder
    private func itemIcon(_ item: WhatsNewItem) -> some View {
        let color = item.iconColor ?? style.tint ?? Color.accentColor
        if let symbolName = item.symbolName {
            Image(systemName: symbolName)
                .foregroundStyle(color)
                .accessibilityHidden(true)
        } else if let icon = item.icon {
            icon
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
    }
}

private struct OptionalRowBackground: ViewModifier {
    let color: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if let color {
            content.listRowBackground(color)
        } else {
            content
        }
    }
}

private struct WhatsNewListBackground: ViewModifier {
    let color: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if let color {
            content
                .scrollContentBackground(.hidden)
                .background(color)
        } else {
            content
        }
    }
}

private struct OptionalTint: ViewModifier {
    let color: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if let color {
            content.tint(color)
        } else {
            content
        }
    }
}

private struct OptionalSheetBackground: ViewModifier {
    let color: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if let color {
            content
                .background(color)
                .presentationBackground(color)
        } else {
            content
        }
    }
}
