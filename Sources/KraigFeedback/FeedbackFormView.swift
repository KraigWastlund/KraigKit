import SwiftUI

/// A plain message box and send button. Labels are parameters so the app can replace the wording.
public struct FeedbackFormView: View {
    @ObservedObject private var sender: FeedbackSender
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
                TextEditor(text: Binding(
                    get: { sender.draft },
                    set: { sender.updateDraft($0) }
                ))
                .frame(minHeight: 120)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.separator)
                }
                Text(statusText(sender.status))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(sendTitle) {
                    Task { await sender.submit() }
                }
                .disabled(sender.status == .sending)
            }
            .padding()
            .navigationTitle(title)
        }
    }
}
