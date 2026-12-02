import PhotosUI
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Colors the app can apply to ``FeedbackFormView``. Nil uses the system color.
/// The kit does not choose an app's tint or background.
public struct FeedbackFormStyle: Equatable, Sendable {
    public var tint: Color?
    public var background: Color?
    public var foreground: Color?
    public var secondary: Color?
    /// Font for the Send button. Nil keeps the system font.
    public var sendFont: Font?
    /// Fill behind the message box. Nil keeps the system text editor background.
    public var messageBackground: Color?
    /// Optional line under the status. Nil or empty hides it.
    public var footnote: String?
    /// Kept so 0.2.6 call sites still compile. The form ignores this value.
    /// The message box fills the sheet and its floor is ``FeedbackFormLayout/messageFloor`` (96 points).
    @available(*, deprecated, message: "Ignored; the kit owns the layout")
    public var messageMinimumHeight: CGFloat {
        get { storedMessageMinimumHeight }
        set { storedMessageMinimumHeight = newValue }
    }

    private var storedMessageMinimumHeight: CGFloat
    /// Stroke around the message box. Nil uses the system separator.
    public var messageBorderColor: Color?
    /// Stroke width around the message box. The default is 1.
    public var messageBorderWidth: CGFloat

    public init(
        tint: Color? = nil,
        background: Color? = nil,
        foreground: Color? = nil,
        secondary: Color? = nil,
        sendFont: Font? = nil,
        messageBackground: Color? = nil,
        footnote: String? = nil,
        messageMinimumHeight: CGFloat = 120,
        messageBorderColor: Color? = nil,
        messageBorderWidth: CGFloat = 1
    ) {
        self.tint = tint
        self.background = background
        self.foreground = foreground
        self.secondary = secondary
        self.sendFont = sendFont
        self.messageBackground = messageBackground
        self.footnote = footnote
        self.storedMessageMinimumHeight = messageMinimumHeight
        self.messageBorderColor = messageBorderColor
        self.messageBorderWidth = messageBorderWidth
    }

    public static let system = FeedbackFormStyle()

    public static func == (lhs: FeedbackFormStyle, rhs: FeedbackFormStyle) -> Bool {
        lhs.tint == rhs.tint
            && lhs.background == rhs.background
            && lhs.foreground == rhs.foreground
            && lhs.secondary == rhs.secondary
            && lhs.sendFont == rhs.sendFont
            && lhs.messageBackground == rhs.messageBackground
            && lhs.footnote == rhs.footnote
            && lhs.storedMessageMinimumHeight == rhs.storedMessageMinimumHeight
            && lhs.messageBorderColor == rhs.messageBorderColor
            && lhs.messageBorderWidth == rhs.messageBorderWidth
    }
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

/// Accessibility identifiers for the feedback form. UI tests can look these up.
public enum FeedbackAccessibility {
    public static let messageIdentifier = "kraigkit.feedback.message"
    public static let sendIdentifier = "kraigkit.feedback.send"
    public static let screenshotIdentifier = "kraigkit.feedback.screenshot"
}

/// Framing the kit owns. Apps do not set these.
enum FeedbackFormLayout {
    static let horizontalPadding: CGFloat = 24
    static let verticalPadding: CGFloat = 16
    static let spacing: CGFloat = 12
    /// The message box never goes below this, and otherwise fills the sheet down to the safe area or the keyboard.
    static let messageFloor: CGFloat = 96
}

/// A plain message box. Send is the top-right confirmation button. Labels are parameters so the app can replace the wording.
/// Presented as a sheet, it shows the grab bar and dismisses by dragging. There is no Done, Cancel, or Close button.
/// While a send is in flight, a centered spinner overlay covers the form. The bottom status line is not shown then.
/// After a successful send, a checkmark and ``FeedbackSentConfirmation/message`` stay up for ``FeedbackSentConfirmation/duration``,
/// VoiceOver is told, ``onSent`` runs, and the sheet closes. Pass `sentConfirmation: nil` to keep the sheet up.
public struct FeedbackFormView: View {
    @ObservedObject private var sender: FeedbackSender
    @Environment(\.feedbackFormStyle) private var style
    @Environment(\.dismiss) private var dismiss
    @State private var confirmationTask: Task<Void, Never>? = nil
    @State private var pickerItem: PhotosPickerItem?
    @State private var screenshotPreview: Image?
    private let title: String
    private let messagePrompt: String
    private let sendTitle: String
    private let attachTitle: String
    private let removeTitle: String
    private let statusText: (FeedbackFormStatus) -> String
    private let sentConfirmation: FeedbackSentConfirmation?
    private let onSent: (@MainActor () -> Void)?
    private let sleep: @MainActor (TimeInterval) async -> Void
    private let announce: @MainActor (String) async -> Void
    private let footnoteContent: AnyView

    public init(
        sender: FeedbackSender,
        title: String = "Feedback",
        messagePrompt: String = "Message",
        sendTitle: String = "Send",
        attachTitle: String = "Attach screenshot",
        removeTitle: String = "Remove",
        statusText: @escaping (FeedbackFormStatus) -> String = FeedbackFormStatus.plainText,
        sentConfirmation: FeedbackSentConfirmation? = .standard,
        onSent: (@MainActor () -> Void)? = nil,
        @ViewBuilder footnote: () -> some View = { EmptyView() }
    ) {
        self.init(
            sender: sender,
            title: title,
            messagePrompt: messagePrompt,
            sendTitle: sendTitle,
            attachTitle: attachTitle,
            removeTitle: removeTitle,
            statusText: statusText,
            sentConfirmation: sentConfirmation,
            onSent: onSent,
            sleep: { seconds in
                try? await Task.sleep(for: .seconds(seconds))
            },
            announce: { message in
                await AccessibilityNotification.Announcement(message).post()
            },
            footnote: footnote
        )
    }

    /// Tests pass `sleep` and `announce`. The sheet still closes through ``dismiss``.
    init(
        sender: FeedbackSender,
        title: String = "Feedback",
        messagePrompt: String = "Message",
        sendTitle: String = "Send",
        attachTitle: String = "Attach screenshot",
        removeTitle: String = "Remove",
        statusText: @escaping (FeedbackFormStatus) -> String = FeedbackFormStatus.plainText,
        sentConfirmation: FeedbackSentConfirmation? = .standard,
        onSent: (@MainActor () -> Void)? = nil,
        sleep: @escaping @MainActor (TimeInterval) async -> Void,
        announce: @escaping @MainActor (String) async -> Void,
        @ViewBuilder footnote: () -> some View = { EmptyView() }
    ) {
        self.sender = sender
        self.title = title
        self.messagePrompt = messagePrompt
        self.sendTitle = sendTitle
        self.attachTitle = attachTitle
        self.removeTitle = removeTitle
        self.statusText = statusText
        self.sentConfirmation = sentConfirmation
        self.onSent = onSent
        self.sleep = sleep
        self.announce = announce
        self.footnoteContent = AnyView(footnote())
    }

    public var body: some View {
        NavigationStack {
            formColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay {
                if Self.showsSendingOverlay(sender.status) {
                    sendingOverlay
                } else if let confirmation = sentConfirmation, Self.showsSentConfirmation(sender.status, confirmation: confirmation) {
                    sentConfirmationView(confirmation)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendTitle) {
                        Task { await sender.submit() }
                    }
                    .font(style.sendFont)
                    .disabled(!Self.sendIsEnabled(sender.status, confirmation: sentConfirmation))
                    .accessibilityIdentifier(FeedbackAccessibility.sendIdentifier)
                    .accessibilityLabel(sendTitle)
                }
            }
        }
        .modifier(FeedbackFormChrome(style: style))
        .onChange(of: sender.status) { _, status in
            if status == .sent {
                pickerItem = nil
                screenshotPreview = nil
            }
            startSentConfirmation(for: status)
        }
        .onChange(of: pickerItem) { _, item in
            Task { await loadScreenshot(item) }
        }
        .onDisappear {
            confirmationTask?.cancel()
        }
    }

    /// The message box fills leftover height down to the safe area, or the keyboard, and never shorter than ``FeedbackFormLayout/messageFloor``.
    private var messageBox: some View {
        TextEditor(text: Binding(
            get: { sender.draft },
            set: { sender.updateDraft($0) }
        ))
        .foregroundStyle(style.foreground ?? .primary)
        .scrollContentBackground(style.messageBackground == nil ? .automatic : .hidden)
        .background(style.messageBackground ?? Color.clear)
        .frame(minHeight: FeedbackFormLayout.messageFloor, maxHeight: .infinity)
        .overlay {
            messageBorder
        }
        .accessibilityIdentifier(FeedbackAccessibility.messageIdentifier)
        .accessibilityLabel(messagePrompt)
    }

    private var formColumn: some View {
        let status = statusText(sender.status)
        return VStack(alignment: .leading, spacing: FeedbackFormLayout.spacing) {
            Text(messagePrompt)
                .foregroundStyle(style.foreground ?? .primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            messageBox
            screenshotRow
            if !status.isEmpty, Self.showsStatusLine(sender.status) {
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(style.secondary ?? .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let detail = sender.failureDetail, Self.showsErrorCode(sender.status) {
                Text(detail.localizedCodeLine)
                    .font(.caption2.monospaced())
                    .foregroundStyle(style.secondary ?? .secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let footnote = style.footnote, !footnote.isEmpty {
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(style.secondary ?? .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footnoteContent
        }
        .padding(.horizontal, FeedbackFormLayout.horizontalPadding)
        .padding(.vertical, FeedbackFormLayout.verticalPadding)
    }

    private var screenshotRow: some View {
        HStack(spacing: FeedbackFormLayout.spacing) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(attachTitle, systemImage: "photo")
                    .font(style.sendFont ?? .subheadline)
                    .foregroundStyle(style.tint ?? Color.accentColor)
            }
            .accessibilityIdentifier(FeedbackAccessibility.screenshotIdentifier)
            .disabled(!Self.sendIsEnabled(sender.status, confirmation: sentConfirmation))
            if sender.screenshot != nil {
                if let screenshotPreview {
                    screenshotPreview
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)
                }
                Button(removeTitle) {
                    pickerItem = nil
                    screenshotPreview = nil
                    sender.attachScreenshot(nil)
                }
                .font(.subheadline)
                .foregroundStyle(style.secondary ?? .secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func loadScreenshot(_ item: PhotosPickerItem?) async {
        guard let item else {
            sender.attachScreenshot(nil)
            screenshotPreview = nil
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        sender.attachScreenshot(data)
        screenshotPreview = FeedbackScreenshotPreview.image(from: data)
    }

    static func showsErrorCode(_ status: FeedbackFormStatus) -> Bool {
        if case .failed = status { return true }
        return false
    }

    private var messageBorder: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return Group {
            if let color = style.messageBorderColor {
                shape.stroke(color, lineWidth: style.messageBorderWidth)
            } else {
                shape.stroke(.separator, lineWidth: style.messageBorderWidth)
            }
        }
    }

    /// Centered spinner overlay. Replaces the bottom status line while a send is in flight.
    static func showsSendingOverlay(_ status: FeedbackFormStatus) -> Bool {
        status == .sending
    }

    /// The bottom status line is hidden while the sending overlay is up, so the two never appear together.
    static func showsStatusLine(_ status: FeedbackFormStatus) -> Bool {
        !showsSendingOverlay(status)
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

    private var formOverlayBackground: Color {
        if let background = style.background { return background }
        #if os(iOS)
        return Color(uiColor: .systemBackground)
        #elseif os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color.clear
        #endif
    }

    private var sendingMessage: String {
        FeedbackLocalization.string(
            "Sending…",
            default: "Sending…",
            comment: "Shown with a spinner in a centered overlay while feedback is being sent."
        )
    }

    private var sendingOverlay: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(style.tint ?? Color.accentColor)
            Text(sendingMessage)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(style.foreground ?? .primary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(formOverlayBackground)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sendingMessage)
        .accessibilityAddTraits(.updatesFrequently)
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
        .background(formOverlayBackground)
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

@MainActor
private enum FeedbackScreenshotPreview {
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
