import Foundation

public struct VoiceTaskConversationAnswerItem: Codable, Equatable, Sendable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }

    /// The task this line stands for, when it is one.
    public var taskID: Int64? {
        id.hasPrefix("task:") ? Int64(id.dropFirst("task:".count)) : nil
    }
}

public enum VoiceTaskConversationAnswerSource: String, Codable, Equatable, Sendable {
    case localDeterministic = "local_deterministic"
    case provider
}

public struct VoiceTaskConversationAnswer: Codable, Equatable, Sendable {
    public let text: String
    public let items: [VoiceTaskConversationAnswerItem]
    public let source: VoiceTaskConversationAnswerSource

    public init(
        text: String,
        items: [VoiceTaskConversationAnswerItem] = [],
        source: VoiceTaskConversationAnswerSource
    ) {
        self.text = text
        self.items = items
        self.source = source
    }
}

public enum VoiceTaskConversationBlockReason: Equatable, Sendable {
    case providerUnavailable
    case persistenceUnavailable
    case contextUnavailable
    case referenceUnavailable
    case invalidPlan
    case missingClarificationState
}

public enum VoiceTaskConversationOutcome: Equatable, Sendable {
    case answer(VoiceTaskConversationAnswer)
    case clarification(ClarificationQuestion)
    case review(ActionPlan)
    case canceled
    case blocked(VoiceTaskConversationBlockReason)
}

public struct VoiceTaskConversationOrchestrationState: Codable, Equatable, Sendable {
    public let sessionID: UUID
    public let originalSourceTurnID: UUID
    public let route: VoiceCommandRoutingResult
    public let intents: [ConversationTaskIntent]
    public var clarification: ClarificationSession
    public var referenceCandidates: [ConversationReferenceCandidate]?
    public var referenceClarificationTurns: [ClarificationTurn]
    public var resolvedReferenceCandidate: ConversationReferenceCandidate?
    public var resolvedReferenceReason: String?
    public var pendingReviewPlan: ActionPlan?

    public init(
        sessionID: UUID,
        originalSourceTurnID: UUID,
        route: VoiceCommandRoutingResult,
        intents: [ConversationTaskIntent],
        clarification: ClarificationSession,
        referenceCandidates: [ConversationReferenceCandidate]? = nil,
        referenceClarificationTurns: [ClarificationTurn] = [],
        resolvedReferenceCandidate: ConversationReferenceCandidate? = nil,
        resolvedReferenceReason: String? = nil,
        pendingReviewPlan: ActionPlan? = nil
    ) {
        self.sessionID = sessionID
        self.originalSourceTurnID = originalSourceTurnID
        self.route = route
        self.intents = intents
        self.clarification = clarification
        self.referenceCandidates = referenceCandidates
        self.referenceClarificationTurns = referenceClarificationTurns
        self.resolvedReferenceCandidate = resolvedReferenceCandidate
        self.resolvedReferenceReason = resolvedReferenceReason
        self.pendingReviewPlan = pendingReviewPlan
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID
        case originalSourceTurnID
        case route
        case intents
        case clarification
        case referenceCandidates
        case referenceClarificationTurns
        case resolvedReferenceCandidate
        case resolvedReferenceReason
        case pendingReviewPlan
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sessionID: try values.decode(UUID.self, forKey: .sessionID),
            originalSourceTurnID: try values.decode(
                UUID.self,
                forKey: .originalSourceTurnID
            ),
            route: try values.decode(
                VoiceCommandRoutingResult.self,
                forKey: .route
            ),
            intents: try values.decode(
                [ConversationTaskIntent].self,
                forKey: .intents
            ),
            clarification: try values.decode(
                ClarificationSession.self,
                forKey: .clarification
            ),
            referenceCandidates: try values.decodeIfPresent(
                [ConversationReferenceCandidate].self,
                forKey: .referenceCandidates
            ),
            referenceClarificationTurns: try values.decodeIfPresent(
                [ClarificationTurn].self,
                forKey: .referenceClarificationTurns
            ) ?? [],
            resolvedReferenceCandidate: try values.decodeIfPresent(
                ConversationReferenceCandidate.self,
                forKey: .resolvedReferenceCandidate
            ),
            resolvedReferenceReason: try values.decodeIfPresent(
                String.self,
                forKey: .resolvedReferenceReason
            ),
            pendingReviewPlan: try values.decodeIfPresent(
                ActionPlan.self,
                forKey: .pendingReviewPlan
            )
        )
    }
}

public protocol VoiceTaskConversationOrchestrationStateStore: Sendable {
    func load(sessionID: UUID) throws -> VoiceTaskConversationOrchestrationState?
    func save(_ state: VoiceTaskConversationOrchestrationState) throws
    func remove(sessionID: UUID) throws
}

public enum VoiceTaskConversationEvent: Sendable {
    case restore
    case begin(
        route: VoiceCommandRoutingResult,
        requiredSlots: [ClarificationSlot],
        intents: [ConversationTaskIntent],
        referenceRequest: VoiceTaskReferenceRequest?,
        localAnswerItems: [VoiceTaskConversationAnswerItem]
    )
    case proposal(route: VoiceCommandRoutingResult, plan: ActionPlan)
    case clarificationAnswer(String, inputMode: ClarificationInputMode = .typed)
    case cancel
}

public struct VoiceTaskConversationInput: Sendable {
    public let sessionID: UUID
    public let sourceTurnID: UUID
    public let event: VoiceTaskConversationEvent
    public let contextInput: VoiceTaskContextInput?
    public let contextBudget: VoiceTaskContextBudget
    public let currentDate: Date
    public let timeZoneIdentifier: String
    public let availableTools: [ActionTool]

    public init(
        sessionID: UUID,
        sourceTurnID: UUID,
        event: VoiceTaskConversationEvent,
        contextInput: VoiceTaskContextInput? = nil,
        contextBudget: VoiceTaskContextBudget = .init(
            maximumTurns: 12,
            maximumCharacters: 8_000
        ),
        currentDate: Date = Date(),
        timeZoneIdentifier: String = TimeZone.current.identifier,
        availableTools: [ActionTool] = ActionTool.defaultPlanningTools
    ) {
        self.sessionID = sessionID
        self.sourceTurnID = sourceTurnID
        self.event = event
        self.contextInput = contextInput
        self.contextBudget = contextBudget
        self.currentDate = currentDate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.availableTools = availableTools
    }
}

public protocol VoiceTaskConversationOrchestrating: Sendable {
    func handle(_ input: VoiceTaskConversationInput) async -> VoiceTaskConversationOutcome
}

public struct VoiceTaskConversationResolvedReference:
    Equatable,
    Sendable
{
    public let candidate: ConversationReferenceCandidate
    public let reason: String

    public init(
        candidate: ConversationReferenceCandidate,
        reason: String
    ) {
        self.candidate = candidate
        self.reason = reason
    }
}

public protocol VoiceTaskConversationResolutionReporting: Sendable {
    func resolvedReference(
        sessionID: UUID
    ) async -> VoiceTaskConversationResolvedReference?
}

public protocol VoiceTaskConversationReviewLinkPersisting: Sendable {
    func persistReviewLink(
        sessionID: UUID,
        fallbackSourceTurnID: UUID,
        confirmedText: String,
        plan: ActionPlan,
        queueItem: AssistantQueueItem,
        at date: Date
    ) async throws
}

public protocol VoiceTaskConversationReviewPublicationAcknowledging: Sendable {
    func acknowledgeReviewPublication(sessionID: UUID) async throws
}

public protocol VoiceTaskConversationReviewPublicationReconciling: Sendable {
    func hasMatchingPublishedReview(
        sessionID: UUID,
        plan: ActionPlan,
        queueItem: AssistantQueueItem
    ) async throws -> Bool
}

public protocol VoiceTaskReferenceResolving: Sendable {
    func resolve(_ request: VoiceTaskReferenceRequest) -> VoiceTaskReferenceResolution
}

extension VoiceTaskReferenceResolver: VoiceTaskReferenceResolving {}

public protocol VoiceTaskContextAssembling: Sendable {
    func assemble(
        _ input: VoiceTaskContextInput,
        budget: VoiceTaskContextBudget
    ) throws -> VoiceTaskContextAssembly
}

extension VoiceTaskContextAssembler: VoiceTaskContextAssembling {}
