import SwiftUI

/// A plain list of the items the app supplied. There is no theme, artwork, or product copy
/// beyond the title and button title the app passes in.
public struct WhatsNewView: View {
    private let title: String
    private let items: [WhatsNewItem]
    private let dismissTitle: String
    private let onDismiss: () -> Void

    public init(
        title: String = "What's New",
        items: [WhatsNewItem],
        dismissTitle: String = "Done",
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self.items = items
        self.dismissTitle = dismissTitle
        self.onDismiss = onDismiss
    }

    public var body: some View {
        NavigationStack {
            List(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                Button(dismissTitle, action: onDismiss)
            }
        }
    }
}
