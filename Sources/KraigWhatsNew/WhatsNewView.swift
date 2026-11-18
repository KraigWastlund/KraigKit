import SwiftUI

/// Colors the app can apply to ``WhatsNewView``. Nil uses the system color.
/// The kit does not choose an app's tint or background.
public struct WhatsNewStyle: Equatable, Sendable {
    public var tint: Color?
    public var background: Color?
    public var foreground: Color?
    public var secondary: Color?

    public init(tint: Color? = nil, background: Color? = nil, foreground: Color? = nil, secondary: Color? = nil) {
        self.tint = tint
        self.background = background
        self.foreground = foreground
        self.secondary = secondary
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
    private let onDismiss: () -> Void

    /// `dismissTitle` is accepted so existing callers still compile. It is not shown.
    /// The sheet dismisses by dragging.
    public init(
        title: String = "What's New",
        items: [WhatsNewItem],
        dismissTitle: String = "Done",
        onDismiss: @escaping () -> Void = {}
    ) {
        self.title = title
        self.items = items
        self.onDismiss = onDismiss
        _ = dismissTitle
    }

    public var body: some View {
        NavigationStack {
            List(items) { item in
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
