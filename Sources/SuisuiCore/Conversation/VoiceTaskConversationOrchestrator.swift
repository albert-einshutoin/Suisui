import Foundation

private struct VoiceTaskConversationReviewStateMismatchError: Error {}

public actor VoiceTaskConversationOrchestrator:
    VoiceTaskConversationOrchestrating,
    VoiceTaskConversationResolutionReporting,
    VoiceTaskConversationReviewLinkPersisting,
    VoiceTaskConversationReviewPublicationAcknowledging,
    VoiceTaskConversationReviewPublicationReconciling
{
    private let stateStore: any VoiceTaskConversationOrchestrationStateStore
    private let referenceResolver: any VoiceTaskReferenceResolving
    private let validator: ActionPlanValidator
    private let maximumClarificationTurns: Int?
    private let conversationStore:
        (any VoiceTaskConversationStore & ConversationActionLinkStore)?
    private let taskSnapshotFingerprintProvider:
        @Sendable (Int64) throws -> String?
    private var activeInputIDs: [UUID: UUID] = [:]
    private var pendingReviewSourceTurnIDs: [UUID: UUID] = [:]
    private var pendingReviewClarificationTurns:
        [UUID: [ClarificationTurn]] = [:]

    public init(
        stateStore: any VoiceTaskConversationOrchestrationStateStore,
        referenceResolver: any VoiceTaskReferenceResolving = VoiceTaskReferenceResolver(),
        validator: ActionPlanValidator = ActionPlanValidator(),
        maximumClarificationTurns: Int? = nil
    ) {
        self.stateStore = stateStore
        self.referenceResolver = referenceResolver
        self.validator = validator
        self.maximumClarificationTurns = maximumClarificationTurns.map { max(1, $0) }
        conversationStore = nil
        taskSnapshotFingerprintProvider = { _ in nil }
    }

    public init(
        stateStore: any VoiceTaskConversationOrchestrationStateStore,
        conversationStore:
            any VoiceTaskConversationStore & ConversationActionLinkStore,
        taskSnapshotFingerprintProvider:
            @escaping @Sendable (Int64) throws -> String? = { _ in nil },
        referenceResolver: any VoiceTaskReferenceResolving =
            VoiceTaskReferenceResolver(),
        validator: ActionPlanValidator = ActionPlanValidator(),
        maximumClarificationTurns: Int? = nil
    ) {
        self.stateStore = stateStore
        self.referenceResolver = referenceResolver
        self.validator = validator
        self.maximumClarificationTurns = maximumClarificationTurns.map { max(1, $0) }
        self.conversationStore = conversationStore
        self.taskSnapshotFingerprintProvider =
            taskSnapshotFingerprintProvider
    }

    public func handle(_ input: VoiceTaskConversationInput) async -> VoiceTaskConversationOutcome {
        // Cancellation and replacement invalidate pending publication before it
        // can commit a checkpoint.
        if case .cancel = input.event {
            activeInputIDs.removeValue(forKey: input.sessionID)
        } else {
            activeInputIDs[input.sessionID] = input.sourceTurnID
        }
        switch input.event {
        case .proposal(let route, let plan):
            guard validator.validate(plan).isValid,
                  plan.actions.allSatisfy({ input.availableTools.contains($0.tool) }) else {
                return .blocked(.invalidPlan)
            }
            let state = VoiceTaskConversationOrchestrationState(
                sessionID: input.sessionID, originalSourceTurnID: input.sourceTurnID,
                route: route, intents: [],
                clarification: ClarificationSession(route: route, requiredSlots: [])
            )
            return persistPendingReviewOutcome(
                .review(plan), state: state, sessionID: input.sessionID,
                inputID: input.sourceTurnID, clarificationTurns: []
            )
        case .restore:
            do {
                guard let state = try stateStore.load(
                    sessionID: input.sessionID
                ) else {
                    return .canceled
                }
                if let plan = state.pendingReviewPlan {
                    let outcome = VoiceTaskConversationOutcome.review(plan)
                    rememberReviewSource(
                        outcome,
                        sessionID: input.sessionID,
                        sourceTurnID: state.originalSourceTurnID,
                        clarificationTurns:
                            clarificationTurns(in: state)
                    )
                    return outcome
                }
                // A crash can occur after the next question is checkpointed but
                // before the UI cancels it. The durable answer trail owns this limit.
                if let maximumClarificationTurns,
                   clarificationTurns(in: state).count >= maximumClarificationTurns {
                    try stateStore.remove(sessionID: input.sessionID)
                    return .canceled
                }
                if state.referenceCandidates != nil {
                    return .clarification(
                        referenceClarificationQuestion
                    )
                }
                guard let question = state.clarification.currentQuestion else {
                    return .blocked(.invalidPlan)
                }
                return .clarification(question)
            } catch {
                return .blocked(.persistenceUnavailable)
            }

        case .cancel:
            do {
                try stateStore.remove(sessionID: input.sessionID)
                return .canceled
            } catch {
                return .blocked(.persistenceUnavailable)
            }

        case let .clarificationAnswer(answer, inputMode):
            return await resumeClarification(
                input: input,
                answer: answer,
                inputMode: inputMode
            )

        case let .begin(route, requiredSlots, intents, referenceRequest, localAnswerItems):
            let resolvedIntents: [ConversationTaskIntent]
            var resolvedReferenceCandidate:
                ConversationReferenceCandidate? = nil
            var resolvedReferenceReason: String? = nil
            if let referenceRequest {
                switch referenceResolver.resolve(referenceRequest) {
                case let .resolved(target, reason):
                    resolvedIntents = VoiceTaskConversationPlan.applying(
                        target: target,
                        to: intents
                    )
                    resolvedReferenceCandidate =
                        referenceRequest.candidates.first {
                            $0.target == target
                        }
                    resolvedReferenceReason =
                        Self.resolutionReasonLabel(reason)
                case let .needsClarification(candidates):
                    guard !candidates.isEmpty else {
                        return .blocked(.referenceUnavailable)
                    }
                    let clarification = ClarificationSession(
                        route: route,
                        requiredSlots: [.taskTitle]
                    )
                    guard let question = clarification.currentQuestion else {
                        return .blocked(.invalidPlan)
                    }
                    let state = VoiceTaskConversationOrchestrationState(
                        sessionID: input.sessionID,
                        originalSourceTurnID: input.sourceTurnID,
                        route: route,
                        intents: intents,
                        clarification: clarification,
                        referenceCandidates: candidates
                    )
                    do {
                        try saveOrchestrationState(state)
                        return .clarification(
                            ClarificationQuestion(
                                slot: question.slot,
                                prompt:
                                    referenceClarificationQuestion.prompt
                            )
                        )
                    } catch {
                        return .blocked(.persistenceUnavailable)
                    }
                case .unavailable:
                    return .blocked(.referenceUnavailable)
                }
            } else {
                resolvedIntents = intents
            }

            // A deterministic preparer has already converted the utterance
            // into typed intents. In that case the generic router's low
            // confidence must not invent an unrelated clarification (for
            // example, asking for a project after a scoped "List tasks").
            // Explicit missing slots still win and are asked one at a time.
            if !requiredSlots.isEmpty
                || (resolvedIntents.isEmpty && route.needsClarification)
            {
                let clarification = ClarificationSession(
                    route: route,
                    requiredSlots: requiredSlots.isEmpty ? nil : requiredSlots
                )
                guard let question = clarification.currentQuestion else {
                    return .blocked(.invalidPlan)
                }
                let state = VoiceTaskConversationOrchestrationState(
                    sessionID: input.sessionID,
                    originalSourceTurnID: input.sourceTurnID,
                    route: route,
                    intents: resolvedIntents,
                    clarification: clarification
                )
                do {
                    try saveOrchestrationState(state)
                    return .clarification(question)
                } catch {
                    return .blocked(.persistenceUnavailable)
                }
            }

            if !resolvedIntents.isEmpty,
               resolvedIntents.allSatisfy({ $0.operation == .list })
            {
                let text = localAnswerItems.isEmpty
                    ? "No matching tasks were found."
                    : localAnswerItems.map(\.label).joined(separator: "\n")
                return .answer(
                    VoiceTaskConversationAnswer(
                        text: text,
                        items: localAnswerItems,
                        source: .localDeterministic
                    )
                )
            }

            if !resolvedIntents.isEmpty {
                let outcome = VoiceTaskConversationPlan.reviewOutcome(
                    validator: validator,
                    intents: resolvedIntents,
                    originalTranscript: route.originalTranscript
                )
                let state = VoiceTaskConversationOrchestrationState(
                    sessionID: input.sessionID,
                    originalSourceTurnID: input.sourceTurnID,
                    route: route,
                    intents: resolvedIntents,
                    clarification: ClarificationSession(
                        route: route,
                        requiredSlots: []
                    ),
                    resolvedReferenceCandidate:
                        resolvedReferenceCandidate,
                    resolvedReferenceReason: resolvedReferenceReason
                )
                return persistPendingReviewOutcome(
                    outcome,
                    state: state,
                    sessionID: input.sessionID,
                    inputID: input.sourceTurnID,
                    clarificationTurns: []
                )
            }

            return .blocked(.providerUnavailable)
        }
    }

    public func resolvedReference(
        sessionID: UUID
    ) -> VoiceTaskConversationResolvedReference? {
        guard let state = try? stateStore.load(sessionID: sessionID),
              let candidate = state.resolvedReferenceCandidate
        else {
            return nil
        }
        return VoiceTaskConversationResolvedReference(
            candidate: candidate,
            reason: state.resolvedReferenceReason
                ?? "Resolved from the current conversation."
        )
    }

    public func persistReviewLink(
        sessionID: UUID,
        fallbackSourceTurnID: UUID,
        confirmedText: String,
        plan: ActionPlan,
        queueItem: AssistantQueueItem,
        at date: Date
    ) async throws {
        guard let conversationStore else {
            // The original initializer remains source-compatible for Core-only
            // clients. Production uses the persistence-enabled initializer;
            // callers that deliberately construct the legacy variant keep the
            // pre-link behavior instead of failing an otherwise valid review.
            return
        }
        let durableState = try stateStore.load(sessionID: sessionID)
        guard durableState?.pendingReviewPlan == plan else {
            throw VoiceTaskConversationReviewStateMismatchError()
        }
        let sourceTurnID = durableState?.originalSourceTurnID
            ?? pendingReviewSourceTurnIDs[sessionID]
            ?? fallbackSourceTurnID
        let clarificationTurns = durableState.map(
            clarificationTurns(in:)
        ) ?? pendingReviewClarificationTurns[sessionID] ?? []
        if try conversationStore.loadSession(id: sessionID) == nil {
            try conversationStore.createSession(
                VoiceTaskConversationSession(
                    id: sessionID,
                    title: "Voice task conversation",
                    entryPoint: .voiceCommand,
                    createdAt: date
                )
            )
        }
        var turns = try [
            VoiceTaskConversationTurn(
                id: sourceTurnID,
                sessionID: sessionID,
                author: .user,
                // Planning does not itself prove the user confirmed the STT
                // wording. Keep it in the transcript retention class instead
                // of promoting it to indefinitely retained confirmed text.
                // The durable route is the captured user input; a provider's
                // ActionPlan.userInput is not trusted as transcript evidence.
                rawTranscript: durableState?.route.originalTranscript,
                userConfirmedText: nil,
                createdAt: date
            ),
        ]
        for (index, turn) in clarificationTurns.enumerated() {
            let offset = Double(index * 2 + 1) / 1_000_000
            turns.append(
                try VoiceTaskConversationTurn(
                    sessionID: sessionID,
                    author: .assistant,
                    rawTranscript: turn.question.prompt,
                    userConfirmedText: nil,
                    createdAt: date.addingTimeInterval(offset)
                )
            )
            turns.append(
                try VoiceTaskConversationTurn(
                    sessionID: sessionID,
                    author: .user,
                    // A typed answer is explicit text confirmation. A voice
                    // answer is still unconfirmed STT and must remain under
                    // the shorter raw-transcript retention policy.
                    rawTranscript: turn.inputMode == .voice
                        ? turn.answer.planningValue : nil,
                    userConfirmedText: turn.inputMode == .typed
                        ? turn.answer.planningValue : nil,
                    createdAt: date.addingTimeInterval(
                        offset + 1 / 1_000_000
                    )
                )
            )
        }
        let actionLink =
            try ConversationActionLinkCoordinator().makeReviewLink(
                sessionID: sessionID,
                sourceTurnID: sourceTurnID,
                plan: plan,
                queueItem: queueItem,
                taskSnapshotFingerprintProvider:
                    taskSnapshotFingerprintProvider
            )
        // SQLite commits the complete review trail and its causal link in one
        // transaction. Custom stores retain ordered compatibility behavior,
        // while production cannot expose a partial review after a crash.
        try conversationStore.saveReviewBundle(
            turns: turns,
            actionLink: actionLink
        )
    }

    public func acknowledgeReviewPublication(
        sessionID: UUID
    ) async throws {
        try stateStore.remove(sessionID: sessionID)
        pendingReviewSourceTurnIDs.removeValue(forKey: sessionID)
        pendingReviewClarificationTurns.removeValue(forKey: sessionID)
    }

    public func hasMatchingPublishedReview(
        sessionID: UUID,
        plan: ActionPlan,
        queueItem: AssistantQueueItem
    ) async throws -> Bool {
        guard let conversationStore,
              let link = try conversationStore.latestActionLink(
                  assistantQueueItemID: queueItem.id
              )
        else {
            return false
        }
        return link.sessionID == sessionID
            && link.actionPlanID == plan.id
            && link.assistantQueueItemID == queueItem.id
            && link.reviewedFingerprint == queueItem.contentFingerprint
    }

    private func resumeClarification(
        input: VoiceTaskConversationInput,
        answer: String,
        inputMode: ClarificationInputMode
    ) async -> VoiceTaskConversationOutcome {
        let loadedState: VoiceTaskConversationOrchestrationState
        do {
            guard let state = try stateStore.load(sessionID: input.sessionID) else {
                return .blocked(.missingClarificationState)
            }
            loadedState = state
        } catch {
            return .blocked(.persistenceUnavailable)
        }

        var state = loadedState
        if let plan = state.pendingReviewPlan {
            let outcome = VoiceTaskConversationOutcome.review(plan)
            rememberReviewSource(
                outcome,
                sessionID: input.sessionID,
                sourceTurnID: state.originalSourceTurnID,
                clarificationTurns: clarificationTurns(in: state)
            )
            return outcome
        }
        if let referenceCandidates = state.referenceCandidates {
            return resumeReferenceClarification(
                input: input,
                answer: answer,
                inputMode: inputMode,
                state: state,
                candidates: referenceCandidates
            )
        }
        switch state.clarification.answer(answer, inputMode: inputMode) {
        case .needsClarification:
            do {
                try saveOrchestrationState(state)
                guard let question = state.clarification.currentQuestion else {
                    return .blocked(.invalidPlan)
                }
                return .clarification(question)
            } catch {
                return .blocked(.persistenceUnavailable)
            }

        case .resolved:
            guard let result = state.clarification.result else {
                return .blocked(.invalidPlan)
            }
            let intents = VoiceTaskConversationPlan.applying(
                clarificationAnswers: result.answers,
                to: state.intents
            )
            let outcome: VoiceTaskConversationOutcome
            guard !intents.isEmpty else {
                return .blocked(.providerUnavailable)
            }
            outcome = VoiceTaskConversationPlan.reviewOutcome(
                validator: validator,
                intents: intents,
                originalTranscript: result.originalTranscript
            )
            return persistPendingReviewOutcome(
                outcome,
                state: state,
                sessionID: input.sessionID,
                inputID: input.sourceTurnID,
                clarificationTurns: result.turns
            )
        }
    }

    private func resumeReferenceClarification(
        input: VoiceTaskConversationInput,
        answer: String,
        inputMode: ClarificationInputMode,
        state: VoiceTaskConversationOrchestrationState,
        candidates: [ConversationReferenceCandidate]
    ) -> VoiceTaskConversationOutcome {
        let clarificationTurn = ClarificationTurn(
            slot: .taskTitle,
            question: referenceClarificationQuestion,
            response: answer,
            answer: .text(answer),
            inputMode: inputMode
        )
        let request = VoiceTaskReferenceRequest(
            sessionID: input.sessionID,
            utterance: answer,
            candidateOrderingFingerprint:
                VoiceTaskReferenceResolver.orderingFingerprint(
                    for: candidates
                ),
            candidates: candidates
        )
        switch referenceResolver.resolve(request) {
        case let .resolved(target, reason):
            let outcome = VoiceTaskConversationPlan.reviewOutcome(
                validator: validator,
                intents: VoiceTaskConversationPlan.applying(target: target, to: state.intents),
                originalTranscript: state.route.originalTranscript
            )
            var pendingState = state
            pendingState.referenceClarificationTurns.append(
                clarificationTurn
            )
            pendingState.resolvedReferenceCandidate =
                candidates.first { $0.target == target }
            pendingState.resolvedReferenceReason =
                Self.resolutionReasonLabel(reason)
            return persistPendingReviewOutcome(
                outcome,
                state: pendingState,
                sessionID: input.sessionID,
                inputID: input.sourceTurnID,
                clarificationTurns:
                    pendingState.referenceClarificationTurns
            )
        case let .needsClarification(narrowedCandidates):
            guard !narrowedCandidates.isEmpty else {
                return .blocked(.referenceUnavailable)
            }
            var narrowedState = state
            narrowedState.referenceCandidates = narrowedCandidates
            narrowedState.referenceClarificationTurns.append(
                clarificationTurn
            )
            do {
                try saveOrchestrationState(narrowedState)
                return .clarification(
                    referenceClarificationQuestion
                )
            } catch {
                return .blocked(.persistenceUnavailable)
            }
        case .unavailable:
            return .blocked(.referenceUnavailable)
        }
    }

    private func rememberReviewSource(
        _ outcome: VoiceTaskConversationOutcome,
        sessionID: UUID,
        sourceTurnID: UUID,
        clarificationTurns: [ClarificationTurn] = []
    ) {
        guard case .review = outcome else {
            return
        }
        pendingReviewSourceTurnIDs[sessionID] = sourceTurnID
        pendingReviewClarificationTurns[sessionID] = clarificationTurns
    }

    private var referenceClarificationQuestion: ClarificationQuestion {
        ClarificationQuestion(
            slot: .taskTitle,
            prompt: "Which task or project did you mean?"
        )
    }

    private static func resolutionReasonLabel(
        _ reason: VoiceTaskReferenceResolutionReason
    ) -> String {
        switch reason {
        case .explicitIdentifier:
            "Matched an explicit identifier."
        case .selectedTask:
            "Matched the selected Task."
        case .selectedProject:
            "Matched the selected Project."
        case .previousActionLink:
            "Matched the previous reviewed action."
        case .stableOrdinal:
            "Matched the reviewed list position."
        case .uniqueCandidate:
            "Matched a unique name."
        case .confirmedFact:
            "Matched a user-confirmed fact."
        }
    }

    private func clarificationTurns(
        in state: VoiceTaskConversationOrchestrationState
    ) -> [ClarificationTurn] {
        if !state.referenceClarificationTurns.isEmpty {
            return state.referenceClarificationTurns
        }
        return state.clarification.result?.turns
            ?? state.clarification.turns
    }

    private func persistPendingReviewOutcome(
        _ outcome: VoiceTaskConversationOutcome,
        state: VoiceTaskConversationOrchestrationState,
        sessionID: UUID,
        inputID: UUID,
        clarificationTurns: [ClarificationTurn]
    ) -> VoiceTaskConversationOutcome {
        guard activeInputIDs[sessionID] == inputID else { return .canceled }
        guard case .review(let plan) = outcome else {
            do {
                // Terminal non-review outcomes must not retain the raw route in
                // a checkpoint that cannot be resumed into useful work.
                try stateStore.remove(sessionID: sessionID)
                pendingReviewSourceTurnIDs.removeValue(forKey: sessionID)
                pendingReviewClarificationTurns.removeValue(forKey: sessionID)
                return outcome
            } catch {
                return .blocked(.persistenceUnavailable)
            }
        }
        var durableState = state
        durableState.pendingReviewPlan = plan
        do {
            // Keep the completed clarification checkpoint until the causal
            // Action Link is durable. A process exit between review rendering
            // and Queue publication can then restore the exact reviewed plan.
            try saveOrchestrationState(durableState)
        } catch {
            return .blocked(.persistenceUnavailable)
        }
        rememberReviewSource(
            outcome,
            sessionID: sessionID,
            sourceTurnID: durableState.originalSourceTurnID,
            clarificationTurns: clarificationTurns
        )
        return outcome
    }

    private func saveOrchestrationState(
        _ state: VoiceTaskConversationOrchestrationState
    ) throws {
        if let conversationStore,
           try conversationStore.loadSession(id: state.sessionID) == nil
        {
            // SQLite checkpoints are children of a Session so retention can
            // remove sensitive paused state with one cascade. Direct Core
            // callers may begin orchestration before a UI workspace creates
            // that parent, so establish the durable boundary here as well.
            try conversationStore.createSession(
                VoiceTaskConversationSession(
                    id: state.sessionID,
                    title: "Voice task conversation",
                    entryPoint: .voiceCommand
                )
            )
        }
        try stateStore.save(state)
    }
}
