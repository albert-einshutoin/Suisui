import Foundation

/// UIが会話・計画・Queueの実行正本を混同しないための、表示専用の
/// conversation workspace stateです。Providerの生出力は意図的に受け取らず、
/// ここを経由して表示できるのは確認済み入力と構造化済みの提案だけです。
public struct VoiceTaskConversationWorkspacePresentation: Equatable, Sendable {
    public enum SessionState: Equatable, Sendable {
        case ready
        case recording
        case transcribing
        case waitingForClarification
        case preparingReview
        case waitingForReview
        case paused
        case archived
        case blocked(message: String)

        public var title: String {
            switch self {
            case .ready:
                String(localized: "Ready")
            case .recording:
                String(localized: "Recording")
            case .transcribing:
                String(localized: "Transcribing")
            case .waitingForClarification:
                String(localized: "Needs clarification")
            case .preparingReview:
                String(localized: "Preparing review")
            case .waitingForReview:
                String(localized: "Waiting for approval")
            case .paused:
                String(localized: "Paused")
            case .archived:
                String(localized: "Archived")
            case .blocked:
                String(localized: "Blocked")
            }
        }
    }

    public struct Scope: Equatable, Sendable {
        public let projectName: String?
        public let taskName: String?
        public let sessionTitle: String

        public init(
            projectName: String? = nil,
            taskName: String? = nil,
            sessionTitle: String = String(localized: "Voice conversation")
        ) {
            self.projectName = Self.nonBlank(projectName)
            self.taskName = Self.nonBlank(taskName)
            self.sessionTitle = Self.nonBlank(sessionTitle)
                ?? String(localized: "Voice conversation")
        }

        /// No Project or Task is attached, so the surface is the Secretary itself
        /// and carries its name.
        public var isGeneral: Bool {
            projectName == nil && taskName == nil
        }

        public var accessibilityValue: String {
            [projectName, taskName, sessionTitle]
                .compactMap { $0 }
                .joined(separator: " · ")
        }

        private static func nonBlank(_ value: String?) -> String? {
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// Something the person said in an earlier run.
    public struct Turn: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let createdAt: Date
        /// Only explicitly confirmed text may enter a Turn. This avoids accidentally rendering raw STT/provider
        /// payloads in a conversation history surface.
        public let text: String

        public init(
            id: UUID = UUID(),
            text: String,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.text = VoiceTaskConversationWorkspacePresentation.redactedPreview(text)
            self.createdAt = createdAt
        }
    }

    public enum TurnListState: Equatable, Sendable {
        case empty
        case loaded(hasMore: Bool)
        case loadingMore
        case failed(message: String)
    }

    public struct Clarification: Equatable, Sendable {
        public let prompt: String

        public init(prompt: String) {
            self.prompt = VoiceTaskConversationWorkspacePresentation.redactedPreview(prompt)
        }
    }

    public struct ResolvedTarget: Equatable, Sendable {
        public let title: String
        public let reason: String

        public init(title: String, reason: String) {
            self.title = VoiceTaskConversationWorkspacePresentation.redactedPreview(title)
            self.reason = VoiceTaskConversationWorkspacePresentation.redactedPreview(reason)
        }
    }

    public struct FactCandidate: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let preview: String
        public let stateLabel: String
        public let sourceLabel: String

        public init(
            id: UUID = UUID(),
            preview: String,
            stateLabel: String,
            sourceLabel: String
        ) {
            self.id = id
            self.preview = VoiceTaskConversationWorkspacePresentation.redactedPreview(preview)
            self.stateLabel = VoiceTaskConversationWorkspacePresentation.redactedPreview(stateLabel)
            self.sourceLabel = VoiceTaskConversationWorkspacePresentation.redactedPreview(sourceLabel)
        }
    }

    public struct Closeout: Equatable, Sendable {
        public let createdCount: Int
        public let changedCount: Int
        public let pendingCount: Int
        public let unresolvedCount: Int

        public init(
            createdCount: Int = 0,
            changedCount: Int = 0,
            pendingCount: Int = 0,
            unresolvedCount: Int = 0
        ) {
            self.createdCount = max(0, createdCount)
            self.changedCount = max(0, changedCount)
            self.pendingCount = max(0, pendingCount)
            self.unresolvedCount = max(0, unresolvedCount)
        }

        public var isEmpty: Bool {
            self == Closeout()
        }
    }

    public let scope: Scope
    public let sessionState: SessionState
    public let clarification: Clarification?
    public let resolvedTarget: ResolvedTarget?
    public let factCandidates: [FactCandidate]
    public let closeout: Closeout

    public init(
        scope: Scope = Scope(),
        sessionState: SessionState = .ready,
        clarification: Clarification? = nil,
        resolvedTarget: ResolvedTarget? = nil,
        factCandidates: [FactCandidate] = [],
        closeout: Closeout = Closeout()
    ) {
        self.scope = scope
        self.sessionState = sessionState
        self.clarification = clarification
        self.resolvedTarget = resolvedTarget
        self.factCandidates = factCandidates
        self.closeout = closeout
    }

    public init(
        phase: VoiceCapturePhase,
        scope: Scope,
        clarificationQuestion: ClarificationQuestion?,
        resolvedTarget: ResolvedTarget?,
        factCandidates: [FactCandidate],
        closeout: Closeout
    ) {
        self.init(
            scope: scope,
            sessionState: Self.sessionState(for: phase),
            clarification: clarificationQuestion.map { Clarification(prompt: $0.prompt) },
            resolvedTarget: resolvedTarget,
            factCandidates: factCandidates,
            closeout: closeout
        )
    }

    /// Whether there is anything to say about how the request was understood.
    public var hasUnderstanding: Bool {
        resolvedTarget != nil || !factCandidates.isEmpty
    }

    private static func sessionState(for phase: VoiceCapturePhase) -> SessionState {
        switch phase {
        case .idle: .ready
        case .recording: .recording
        case .transcribing: .transcribing
        case .needsClarification: .waitingForClarification
        case .generatingPlan: .preparingReview
        case .reviewReady: .waitingForReview
        case .failed(let message): .blocked(message: redactedPreview(message))
        }
    }

    /// Context/facts can originate from users or a provider. Redacting at the
    /// presentation boundary keeps accidental secret echoes from becoming a
    /// second durable/displayable provider transcript.
    public static func redactedPreview(_ value: String, maxLength: Int = 240) -> String {
        let redacted = LocalPathRedactor.redact(DeveloperSecretRedactor().redact(value).text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard redacted.count > maxLength else { return redacted }
        return String(redacted.prefix(maxLength)) + "…"
    }
}
