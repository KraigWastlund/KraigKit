import SwiftUI

/// Colors the app can apply to ``FeedbackFormView``. Nil uses the system color.
/// The kit does not choose an app's tint or background.
public struct FeedbackFormStyle: Equatable, Sendable {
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

    public static let system = FeedbackFormStyle()
}

private struct FeedbackFormStyleKey: EnvironmentKey {
    static let defaultValue = FeedbackFormStyle.system
}

extension EnvironmentValues {
    public var feedbackFormStyle: FeedbackFormStyle {
        get { self[FeedbackFormStyleKey.self] }
        set { self[FeedbackFormStyleKey.self] = newValue }
    }
}

extension View {
    /// Applies ``FeedbackFormStyle`` to feedback forms in this view.
    public func feedbackFormStyle(_ style: FeedbackFormStyle) -> some View {
        environment(\.feedbackFormStyle, style)
    }
}

/// A plain message box. Send is the top-right confirmation button. Labels are parameters so the app can replace the wording.
/// Presented as a sheet, it shows the grab bar and dismisses by dragging. There is no Done, Cancel, or Close button.
public struct FeedbackFormView: View {
    @ObservedObject private var sender: FeedbackSender
    @Environment(\.feedbackFormStyle) private var style
    private let title: String
    private let messagePrompt: String
    private let sendTitle: String
    private let statusText: (FeedbackFormStatus) -> String

    public init(
        sender: FeedbackSender,
        title: String = "Feedback",
        messagePrompt: String = "Message",
        sendTitle: String = "Send",
        statusText: @escaping (FeedbackFormStatus) -> String = FeedbackFormStatus.plainText
    ) {
        self.sender = sender
        self.title = title
        self.messagePrompt = messagePrompt
        self.sendTitle = sendTitle
        self.statusText = statusText
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(messagePrompt)
                    .foregroundStyle(style.foreground ?? .primary)
                TextEditor(text: Binding(
                    get: { sender.draft },
                    set: { sender.updateDraft($0) }
                ))
                .foregroundStyle(style.foreground ?? .primary)
                .frame(minHeight: 120)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.separator)
                }
                Text(statusText(sender.status))
                    .font(.subheadline)
                    .foregroundStyle(style.secondary ?? .secondary)
                if let detail = sender.failureDetail, Self.showsErrorCode(sender.status) {
                    Text(detail.localizedCodeLine)
                        .font(.caption2.monospaced())
                        .foregroundStyle(style.secondary ?? .secondary)
                        .textSelection(.enabled)
                }
            }
            .padding()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendTitle) {
                        Task { await sender.submit() }
                    }
                    .disabled(sender.status == .sending)
                }
            }
        }
        .modifier(FeedbackFormChrome(style: style))
    }

    static func showsErrorCode(_ status: FeedbackFormStatus) -> Bool {
        if case .failed = status { return true }
        return false
    }
}

private struct FeedbackFormChrome: ViewModifier {
    let style: FeedbackFormStyle

    func body(content: Content) -> some View {
        content
            .presentationDragIndicator(.visible)
            .modifier(OptionalTint(color: style.tint))
            .modifier(OptionalSheetBackground(color: style.background))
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
