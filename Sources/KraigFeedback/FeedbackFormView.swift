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
/// After a successful send, a checkmark and ``FeedbackSentConfirmation/message`` stay up for ``FeedbackSentConfirmation/duration``,
/// VoiceOver is told, ``onSent`` runs, and the sheet closes. Pass `sentConfirmation: nil` to keep the sheet up.
public struct FeedbackFormView: View {
    @ObservedObject private var sender: FeedbackSender
    @Environment(\.feedbackFormStyle) private var style
    @Environment(\.dismiss) private var dismiss
    @State private var confirmationTask: Task<Void, Never>? = nil
    private let title: String
    private let messagePrompt: String
    private let sendTitle: String
    private let statusText: (FeedbackFormStatus) -> String
    private let sentConfirmation: FeedbackSentConfirmation?
    private let onSent: (@MainActor () -> Void)?
    private let sleep: @MainActor (TimeInterval) async -> Void
    private let announce: @MainActor (String) async -> Void

    public init(
        sender: FeedbackSender,
        title: String = "Feedback",
        messagePrompt: String = "Message",
        sendTitle: String = "Send",
        statusText: @escaping (FeedbackFormStatus) -> String = FeedbackFormStatus.plainText,
        sentConfirmation: FeedbackSentConfirmation? = .standard,
        onSent: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            sender: sender,
            title: title,
            messagePrompt: messagePrompt,
            sendTitle: sendTitle,
            statusText: statusText,
            sentConfirmation: sentConfirmation,
            onSent: onSent,
            sleep: { seconds in
                try? await Task.sleep(for: .seconds(seconds))
            },
            announce: { message in
                await AccessibilityNotification.Announcement(message).post()
            }
        )
    }

    /// Tests pass `sleep` and `announce`. The sheet still closes through ``dismiss``.
    init(
        sender: FeedbackSender,
        title: String = "Feedback",
        messagePrompt: String = "Message",
        sendTitle: String = "Send",
        statusText: @escaping (FeedbackFormStatus) -> String = FeedbackFormStatus.plainText,
        sentConfirmation: FeedbackSentConfirmation? = .standard,
        onSent: (@MainActor () -> Void)? = nil,
        sleep: @escaping @MainActor (TimeInterval) async -> Void,
        announce: @escaping @MainActor (String) async -> Void
    ) {
        self.sender = sender
        self.title = title
        self.messagePrompt = messagePrompt
        self.sendTitle = sendTitle
        self.statusText = statusText
        self.sentConfirmation = sentConfirmation
        self.onSent = onSent
        self.sleep = sleep
        self.announce = announce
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
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay {
                if let confirmation = sentConfirmation, Self.showsSentConfirmation(sender.status, confirmation: confirmation) {
                    sentConfirmationView(confirmation)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendTitle) {
                        Task { await sender.submit() }
                    }
                    .disabled(!Self.sendIsEnabled(sender.status, confirmation: sentConfirmation))
                }
            }
        }
        .modifier(FeedbackFormChrome(style: style))
        .onChange(of: sender.status) { _, status in
            startSentConfirmation(for: status)
        }
        .onDisappear {
            confirmationTask?.cancel()
        }
    }

    static func showsErrorCode(_ status: FeedbackFormStatus) -> Bool {
        if case .failed = status { return true }
        return false
    }

    static func showsSentConfirmation(_ status: FeedbackFormStatus, confirmation: FeedbackSentConfirmation?) -> Bool {
        status == .sent && confirmation != nil
    }

    /// Send stays enabled until a send starts. It stays disabled while the success confirmation is up.
    static func sendIsEnabled(_ status: FeedbackFormStatus, confirmation: FeedbackSentConfirmation?) -> Bool {
        switch status {
        case .sending:
            false
        case .sent where confirmation != nil:
            false
        default:
            true
        }
    }

    private func sentConfirmationView(_ confirmation: FeedbackSentConfirmation) -> some View {
        VStack(spacing: 16) {
            checkmark
            Text(confirmation.message)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(style.foreground ?? .primary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(style.background ?? Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(confirmation.message)
    }

    private var checkmark: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 64))
            .foregroundStyle(style.tint ?? Color.accentColor)
            .accessibilityHidden(true)
    }

    private func startSentConfirmation(for status: FeedbackFormStatus) {
        confirmationTask?.cancel()
        confirmationTask = nil
        guard status == .sent else { return }
        guard let confirmation = sentConfirmation else {
            onSent?()
            return
        }
        let message = confirmation.message
        let duration = confirmation.duration
        let sleep = sleep
        let announce = announce
        let onSent = onSent
        let dismiss = dismiss
        confirmationTask = Task { @MainActor in
            await FeedbackSentDismissal.perform(
                message: message,
                duration: duration,
                sleep: sleep,
                announce: announce,
                onSent: { onSent?() },
                dismiss: { dismiss() }
            )
        }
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
