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
    /// Color for Attach screenshot, its photo icon, and Remove. Nil uses ``tint``, then the accent color. Send is unchanged.
    public var screenshotButtonTint: Color?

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
        messageBorderWidth: CGFloat = 1,
        screenshotButtonTint: Color? = nil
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
        self.screenshotButtonTint = screenshotButtonTint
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
            && lhs.screenshotButtonTint == rhs.screenshotButtonTint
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
    public static let rateLimitIdentifier = "kraigkit.feedback.rateLimit"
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
/// While a send is in flight, a centered spinner overlay covers the form on a translucent blur. The bottom status line is not shown then. After a send, the same overlay keeps “Feedback sent” and, when a client rate limit applies, an explanation under it. Dismissing the sheet does not cancel an in-flight send.
/// After a successful send, a checkmark and ``FeedbackSentConfirmation/message`` are shown. If a client rate limit applies,
/// the explanation stays up (with a live cooldown countdown) and the sheet is not closed automatically; Send returns when
/// the wait is over. Otherwise the confirmation stays for ``FeedbackSentConfirmation/duration``, VoiceOver is told, ``onSent``
/// runs, and the sheet closes. Pass `sentConfirmation: nil` to skip the overlay.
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
                } else if let confirmation = sentConfirmation, Self.showsSentConfirmation(sender.status, confirmation: confirmation, rateLimited: sender.rateLimitStatus != nil) {
                    sentConfirmationView(confirmation)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendTitle) {
                        _ = sender.beginSubmit()
                    }
                    .font(style.sendFont)
                    .disabled(!Self.sendIsEnabled(sender.status, confirmation: sentConfirmation, rateLimited: sender.rateLimitStatus != nil))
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
        .onAppear { sender.refreshRateLimit() }
        .task {
            while !Task.isCancelled {
                sender.refreshRateLimit()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear {
            // Cancel only the auto-dismiss timer. An in-flight send is owned by the sender and continues.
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

    private var screenshotTint: Color {
        style.screenshotButtonTint ?? style.tint ?? Color.accentColor
    }

    private var screenshotRow: some View {
        HStack(spacing: FeedbackFormLayout.spacing) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(attachTitle, systemImage: "photo")
                    .font(style.sendFont ?? .subheadline)
                    .foregroundStyle(screenshotTint)
            }
            .accessibilityIdentifier(FeedbackAccessibility.screenshotIdentifier)
            .disabled(!Self.sendIsEnabled(sender.status, confirmation: sentConfirmation, rateLimited: sender.rateLimitStatus != nil))
            if sender.screenshot != nil {
                if let screenshotPreview {
                    screenshotPreview
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            if style.screenshotButtonTint != nil {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(screenshotTint, lineWidth: 1)
                            }
                        }
                        .accessibilityHidden(true)
                }
                Button(removeTitle) {
                    pickerItem = nil
                    screenshotPreview = nil
                    sender.attachScreenshot(nil)
                }
                .font(.subheadline)
                .foregroundStyle(style.screenshotButtonTint ?? style.secondary ?? .secondary)
            }
            Spacer(minLength: 0)
        }
        .modifier(OptionalTint(color: style.screenshotButtonTint))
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

    static func showsSentConfirmation(_ status: FeedbackFormStatus, confirmation: FeedbackSentConfirmation?, rateLimited: Bool = false) -> Bool {
        guard confirmation != nil else { return false }
        return status == .sent || rateLimited
    }

    /// Send stays enabled until a send starts. It stays disabled while the success confirmation is up
    /// and while a client rate limit is in effect. It returns when the cooldown reaches zero.
    static func sendIsEnabled(_ status: FeedbackFormStatus, confirmation: FeedbackSentConfirmation?, rateLimited: Bool = false) -> Bool {
        if rateLimited { return false }
        switch status {
        case .sending:
            return false
        case .sent where confirmation != nil:
            return false
        default:
            return true
        }
    }

    /// Auto-close the sheet after the confirmation only when there is no wait to explain.
    static func shouldAutoDismissAfterSend(rateLimited: Bool) -> Bool {
        !rateLimited
    }

    private var sendingMessage: String {
        FeedbackLocalization.string(
            "Sending…",
            default: "Sending…",
            comment: "Shown with a spinner in a centered overlay while feedback is being sent."
        )
    }

    private var formOverlayBackground: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .ignoresSafeArea()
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
        .background { formOverlayBackground }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sendingMessage)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func sentConfirmationView(_ confirmation: FeedbackSentConfirmation) -> some View {
        let explanation = sender.rateLimitStatus.map { FeedbackRateLimitGate.explanation($0, now: Date()) }
        return VStack(spacing: 16) {
            checkmark
            Text(confirmation.message)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(style.foreground ?? .primary)
            if let explanation, !explanation.isEmpty {
                Text(explanation)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(style.secondary ?? .secondary)
                    .accessibilityIdentifier(FeedbackAccessibility.rateLimitIdentifier)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { formOverlayBackground }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(confirmation: confirmation, explanation: explanation))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func accessibilityLabel(confirmation: FeedbackSentConfirmation, explanation: String?) -> String {
        if let explanation, !explanation.isEmpty {
            return "\(confirmation.message) \(explanation)"
        }
        return confirmation.message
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
        let explanation = sender.rateLimitStatus.map { FeedbackRateLimitGate.explanation($0, now: Date()) } ?? ""
        let announcement = explanation.isEmpty ? message : "\(message) \(explanation)"
        let duration = confirmation.duration
        let sleep = sleep
        let announce = announce
        let onSent = onSent
        let dismiss = dismiss
        let autoDismiss = Self.shouldAutoDismissAfterSend(rateLimited: sender.rateLimitStatus != nil)
        confirmationTask = Task { @MainActor in
            if autoDismiss {
                await FeedbackSentDismissal.perform(
                    message: announcement,
                    duration: duration,
                    sleep: sleep,
                    announce: announce,
                    onSent: { onSent?() },
                    dismiss: { dismiss() }
                )
            } else {
                await announce(announcement)
                onSent?()
            }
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
