import Foundation

/// Words written somewhere else and handed to the conversation.
public struct SecretaryHandoff: Equatable, Sendable {
    public let text: String
    /// True only when the person pressed Ask or Return on a highlighted Ask.
    /// Onboarding leaves it false, because nothing there says the words will be
    /// sent to an AI provider.
    public let sendsImmediately: Bool

    public init(text: String, sendsImmediately: Bool) {
        self.text = text
        self.sendsImmediately = sendsImmediately
    }
}

extension VoiceCaptureViewModel {
    /// Words already typed but not sent are kept in front of the new ones and
    /// the whole text waits in the field: sending them unseen could hand over
    /// something the person had decided against.
    public func receive(_ handoff: SecretaryHandoff) async {
        let text = joiningUnsentText(with: handoff.text)
        guard handoff.sendsImmediately, text == handoff.text, canStartRequest else {
            write(text)
            return
        }
        await send(text)
    }
}
