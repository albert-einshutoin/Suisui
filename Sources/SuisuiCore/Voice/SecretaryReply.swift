import Foundation

/// What the conversation says back. Every request that is sent ends in exactly
/// one of these, so nothing a person asks for disappears without a word.
public enum SecretaryReply: Equatable, Sendable {
    /// The plan for the day is ready on Today.
    case dayPlan
    /// The command was handed to the Inbox.
    case inboxTriage(InboxVoiceTriageCommandAction)
    /// Something would change, so it waits for an OK in Review.
    case proposal(itemID: String, summary: String, steps: [Step])
    case answer(text: String, items: [VoiceTaskConversationAnswerItem], basis: AnswerBasis)
    /// `needsProvider` is true when a connected AI provider could have helped.
    case notUnderstood(needsProvider: Bool)
    case failed(message: String, recovery: VoiceCaptureFailureRecovery?)

    /// Enough of one proposed change to recognize it without opening Review.
    public struct Step: Equatable, Sendable {
        public let tool: ActionTool
        public let title: String?
        public let date: ReviewActionField?

        init(_ action: PlanAction) {
            let fields = action.argumentDisplayFields()
            tool = action.tool
            title = fields.first { ["title", "name"].contains($0.key) }
                .map { SecretaryExchange.safe($0.rawValue) }
                .flatMap { $0.isEmpty ? nil : $0 }
            date = fields.first { $0.kind == .timestamp }
        }
    }

    public enum AnswerBasis: Equatable, Sendable {
        /// Worked out on this Mac, without a provider.
        case thisMac
        case provider(id: String, contextCount: Int)
    }
}

/// One request and its reply, kept only while the app is open.
///
/// Replies are deliberately not written to disk: a saved provider answer would
/// be a second copy of private work that the person never asked to keep.
public struct SecretaryExchange: Identifiable, Equatable, Sendable {
    public struct FollowUp: Equatable, Sendable {
        public let question: String
        public let answer: String
    }

    public let id: UUID
    /// As it was typed, for trying again. Show `text` instead.
    let request: String
    /// Empty when a question from an earlier run was picked up again.
    public let text: String
    public internal(set) var followUps: [FollowUp] = []
    public internal(set) var reply: SecretaryReply?

    init(id: UUID, request: String) {
        self.id = id
        self.request = request
        self.text = Self.safe(request)
    }

    public var canTryAgain: Bool { !request.isEmpty }

    mutating func followUp(_ question: String, answer: String) {
        followUps.append(.init(question: Self.safe(question), answer: Self.safe(answer)))
    }

    static func safe(_ text: String) -> String {
        VoiceTaskConversationWorkspacePresentation.redactedPreview(text, maxLength: .max)
    }
}
