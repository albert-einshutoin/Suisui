import Foundation

/// One-shot handoff of the onboarding first capture into the Secretary
/// conversation composer. The text is only prefilled; sending it for review
/// stays a user action, so no provider call or task write happens here.
@MainActor
public final class SecretaryConversationSeed {
    public static let shared = SecretaryConversationSeed()

    private var pendingText: String?

    public init() {}

    /// Returns false for blank input so the caller can keep onboarding open.
    @discardableResult
    public func stage(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }
        pendingText = trimmed
        return true
    }

    /// Delivers the staged capture once so it is never replayed into a later session.
    public func take() -> String? {
        defer { pendingText = nil }
        return pendingText
    }
}
