import SwiftUI

/// A stored secret that a Settings "Delete" button removes from the Keychain.
/// Suisui keeps no copy, so deletion takes a second step that says so.
enum StoredSecretDeletion: String, Identifiable, CaseIterable {
    case openAIAPIKey
    case anthropicAPIKey
    case geminiAPIKey
    case groqAPIKey
    case openRouterAPIKey
    case mcpKeychainSecret

    var id: String { rawValue }

    /// Localization key for the dialog title.
    var titleKey: String {
        switch self {
        case .openAIAPIKey: "Delete the saved OpenAI API key?"
        case .anthropicAPIKey: "Delete the saved Claude API key?"
        case .geminiAPIKey: "Delete the saved Gemini API key?"
        case .groqAPIKey: "Delete the saved Groq API key?"
        case .openRouterAPIKey: "Delete the saved OpenRouter API key?"
        case .mcpKeychainSecret: "Delete this MCP Keychain secret?"
        }
    }

    /// Localization key for the confirm button: the existing button label.
    var confirmTitleKey: String {
        switch self {
        case .openAIAPIKey: "Delete Key"
        case .anthropicAPIKey: "Delete Claude Key"
        case .geminiAPIKey: "Delete Gemini Key"
        case .groqAPIKey: "Delete Groq Key"
        case .openRouterAPIKey: "Delete OpenRouter Key"
        case .mcpKeychainSecret: "Delete Secret"
        }
    }

    static let messageKey =
        "Suisui can't recover this value after it is deleted. To use it again, enter it again."

    var accessibilityIdentifier: String {
        "settings-secret-deletion-\(rawValue)"
    }
}

extension View {
    /// Asks before deleting a stored secret. Confirm runs `perform` with the
    /// pending secret; Cancel (the default) leaves the Keychain unchanged.
    func storedSecretDeletionConfirmation(
        _ pending: Binding<StoredSecretDeletion?>,
        perform: @escaping (StoredSecretDeletion) -> Void
    ) -> some View {
        confirmationDialog(
            localizedDisplay(pending.wrappedValue?.titleKey ?? ""),
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { isPresented in
                    if !isPresented { pending.wrappedValue = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: pending.wrappedValue
        ) { secret in
            Button(localizedDisplay(secret.confirmTitleKey), role: .destructive) {
                pending.wrappedValue = nil
                perform(secret)
            }
            .accessibilityIdentifier("\(secret.accessibilityIdentifier)-confirm")
            Button(localizedDisplay("Cancel"), role: .cancel) {
                pending.wrappedValue = nil
            }
            .accessibilityIdentifier("\(secret.accessibilityIdentifier)-cancel")
        } message: { _ in
            Text(verbatim: localizedDisplay(StoredSecretDeletion.messageKey))
        }
    }
}
