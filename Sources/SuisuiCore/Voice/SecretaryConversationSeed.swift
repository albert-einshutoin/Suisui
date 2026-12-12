import Foundation

/// One-shot handoff of the onboarding first capture into the Secretary
/// conversation composer. The text is only prefilled; sending it for review
/// stays a user action, so no provider call or task write happens here.
///
/// The capture is bound to the Project Board open request that carries it.
/// Only the window that actually applies that request (the scene coordinator
/// hands each request to exactly one scene) can take it, so another Secretary
/// window cannot steal it, and an open request that is never applied leaves
/// nothing that a later, unrelated Secretary open could pick up.
@MainActor
public final class SecretaryConversationSeed {
    public static let shared = SecretaryConversationSeed()

    private var pending: (requestID: UUID, text: String)?

    public init() {}

    /// Returns false for blank input so the caller can keep onboarding open.
    /// A newer capture replaces an undelivered one.
    @discardableResult
    public func stage(_ text: String, requestID: UUID) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }
        pending = (requestID, trimmed)
        return true
    }

    /// Delivers the capture once, and only for the request it was staged with.
    public func take(requestID: UUID) -> String? {
        guard let pending, pending.requestID == requestID else {
            return nil
        }
        self.pending = nil
        return pending.text
    }

    /// Drops the capture when its open request could not be submitted.
    public func discard(requestID: UUID) {
        guard pending?.requestID == requestID else {
            return
        }
        pending = nil
    }
}
