// Opt-in local reads. A completion can release another read, never a write or an approval.
extension MeetingReview {
    struct Step: Sendable {
        var snapshot: Snapshot
        let after: [String]  // Work IDs in this scope, declared before their consumers.
        var evidence: AuditEvidence?
        // Host observations for resumed work, corrected artifacts and a shared budget.
        var preflight: ExecutionCheck.Preflight?
        // nil denotes a single-operation workflow. A failed cross-operation lookup
        // must be represented by an incomplete history, never by dropping this check.
        var effect: Effect?
        var serialRemainingMs: Int?
        var reentry: ResumePolicy.Reentry = .none
        var verification: Verification?
        var reuse: Reuse?
        var requiredLater: [RoutePolicy.Input] = []
        var routing: Routing?
    }

    struct Routing: Sendable {
        let currentPolicyRef: String
        let importance, impact: RoutePolicy.DecisionLimits
        let explicitRemoteConsent: Bool
    }

    private static func needsSettlement(_ input: ExecutionCheck.Input, ledger: ExecutionCheck.Preflight) -> Bool {
        input.prior == "accepted" &&
            (!ledger.complete || ledger.attempts.filter { $0 != .confirmedAbsent } != [.accepted])
    }

    // Both identity and ledger come from the host, never the plan or a model reply.
    struct Effect: Sendable {
        let key: ExecutionCheck.EffectKey
        let history: ExecutionCheck.EffectHistory

        // These bytes stay in the host process. The v1 operation carries references only.
        struct Inspection: Sendable {
            let command: ExecutionCheck.Command
            let capability: ExecutionCheck.Capability?
            var policy: ExecutionCheck.StagePolicy
            let checkpoint: ExecutionCheck.Checkpoint
            let evidence: ExecutionCheck.DecisionEvidence
        }
        var inspection: Inspection?

        func prepare(_ snapshot: Snapshot, ledger: ExecutionCheck.Preflight) throws
            -> (ExecutionCheck.Input, [String]?) {
            let context = snapshot.context
            let result = try ledger.prepare(snapshot.reminder, context: context, effect: key, history: history)
            // A prior operation cannot discharge this one's receipt requirement. Keep the original
            // IDs for reconciliation even if a different attempt has already been accepted.
            var prior = Set(result.pending.map(\.operationRef))
            for row in history.entries {
                // The operation ledger already owns this ID. Counting it twice hides contradictions.
                guard row.operationRef != ledger.operationRef else { throw ProductFailure.denied }
                if row.key == key && row.state == .accepted ||
                    (row.key.causeRef == key.causeRef && (row.state == .running || row.state == .unknown)) {
                    prior.insert(row.operationRef)
                }
            }
            if !history.complete || !prior.isEmpty {
                if !ledger.complete || ledger.attempts.contains(where: { $0 == .unknown || $0 == .running })
                    || ["started", "uncertain"].contains(snapshot.reminder.prior) {
                    prior.insert(ledger.operationRef)
                }
                return (result.input, prior.sorted())
            }
            // Reconciliation of a current attempt also outlives selection and document access.
            if ["started", "uncertain"].contains(result.input.prior) ||
                MeetingReview.needsSettlement(result.input, ledger: ledger) {
                return (result.input, nil)
            }
            guard let selected = snapshot.confirmedDocument, let target = snapshot.target,
                  let edition = target.requiredRevision else { throw ProductFailure.invalid }
            try context.checkOrigin(workId: selected.workId, scopeRef: selected.scopeRef, revision: selected.revision)
            guard selected.documentId == target.path.targetId, selected.documentId == key.targetRef,
                  snapshot.reminder.commandRef == key.effectRef, edition.utf8.elementsEqual(key.targetRevision.utf8)
            else { throw ProductFailure.denied }
            return (result.input, nil)
        }
    }

    struct CauseHistory: Sendable {
        let baseline, target: String
        let findings: [EvalFolioVerification.Finding]
        let complete: Bool
    }

    struct Verification: Sendable {
        let request: EvalFolioVerification.Request
        // Pinned by the scorer when reading the report, independently of today's graph.
        let scoredVersions: [String: String]  // Report artifact ID to immutable version.
        let recorded, current: [String: EvidenceQuery.Provenance]  // Keyed by required branch.
        let graph: EvidenceQuery.Snapshot
        let currentGraph: @Sendable () throws -> EvidenceQuery.Snapshot

        var causes: CauseHistory?

        func passes(for snapshot: Snapshot) throws -> Bool {
            let context = snapshot.context
            guard request.scopeRef == context.scopeRef else { throw ProductFailure.denied }
            let score = try EvalFolioVerification.score(request)
            guard score.verdict == .pass else { return false }
            if let causes {
                guard snapshot.target?.artifactVersion == causes.target else { return false }
                let results = try EvalFolioVerification.assessCauses(request, baselineRevision: causes.baseline,
                    targetRevision: causes.target, findings: causes.findings, historyComplete: causes.complete)
                guard !results.isEmpty, results.allSatisfy({ $0.outcome == .improved }) else { return false }
            }
            // A pass from another report, even in the same scope, proves nothing about this work.
            try context.checkOrigin(workId: graph.workId, scopeRef: graph.scopeRef, revision: graph.revision)
            guard graph.startId == context.workId, graph.sourceRevision == context.revision else {
                throw ProductFailure.stale
            }
            let requirements = Dictionary(uniqueKeysWithValues: request.required.map { ($0.branchRef, $0) })
            for check in request.checks {
                let branch = check.branchRef
                try EvidenceQuery.verifyProvenance(recorded[branch], current: current[branch],
                                                   snapshot: graph, currentSnapshot: currentGraph)
                guard let proof = current[branch] else { throw ProductFailure.uncertain }
                let id = proof.report.artifactId
                guard let version = scoredVersions[id] else { throw ProductFailure.uncertain }
                try ProductWire.require(ProductWire.identifier(version))
                guard let selected = snapshot.confirmedDocument,
                      proof.lineageId == check.lineageRef, proof.startedOrder == check.started,
                      proof.report.producerId == check.checkRef, id == check.evidenceRef,
                      proof.report.versionId == version,
                      proof.report.completedOrder == check.finished,
                      proof.inputs.contains(where: {
                          $0.artifactId == selected.documentId && $0.producerId == check.fixRef &&
                          $0.versionId == check.startRevision && $0.completedOrder == requirements[branch]?.completed
                      }) else { throw ProductFailure.stale }
            }
            return true
        }
    }

    enum StepResult: Equatable, Sendable {
        case blocked
        case unsettledDeliveries(operationRef: String)
        case reviewPriorEffects([String])
        case held(ResumePolicy.Reentry)
        case unverified
        case deferredBudget(RoutePolicy.StageBudget)
        case inspected(Outcome, RunEvaluation.Output?)
        case checkedReminder(ExecutionCheck.Inspection, RunEvaluation.Output)

        var releasesDependents: Bool {
            guard case let .inspected(.reviewed(_, next, gate), score) = self else { return false }
            return next.intent == "finish" && gate.decision == "deny" &&
                (gate.reason == "fulfilled" || gate.reason == "already_accepted") && score?.verdict == "pass"
        }
    }

    // Read-only diagnosis. The host confirms the cause ID, episode and original source IDs.
    // No observation can change permissions, activate a rule or start another operation.
    static func diagnose(context: ProductContext, query: EvidenceQuery.Input, graph: EvidenceQuery.Snapshot,
                         events: [String: EvidenceQuery.Occurrence], event: EvidenceQuery.Occurrence,
                         owners: [(cause: ResumePolicy.Cause, workId: String)], ownerSnapshot: EvidenceQuery.Snapshot,
                         indexComplete: Bool,
                         review: SenseLintReviewCore, purpose: SenseLintReviewCore.LearningPurpose,
                         current: () throws -> EvidenceQuery.Snapshot) throws -> SenseLintReviewCore.Learning {
        try context.validate()
        try context.checkOrigin(workId: graph.workId, scopeRef: graph.scopeRef, revision: graph.revision)
        try ProductWire.bound(events.count <= 128 && query.edges.count <= 1024)
        guard graph.startId == context.workId, graph.sourceRevision == context.revision,
              query.edges.allSatisfy(\.visible) else { throw ProductFailure.denied }
        // A single generation covers ownership, source assignments and access, including revocation.
        try graph.check(ownerSnapshot)
        let groups = try EvidenceQuery.occurrences(query, byDocumentEdge: events, snapshot: graph,
                                                   currentSnapshot: current)
        guard let paths = groups[event] else { throw ProductFailure.uncertain }
        let episode = ResumePolicy.Cause(scopeRef: context.scopeRef, causeID: event.causeId,
                                         episodeID: event.occurrenceId)
        switch try ResumePolicy.assessCause(episode, bindings: owners, complete: indexComplete) {
        case .existing(let id):
            guard id == context.workId else { throw ProductFailure.denied }
        case .unseen, .unknown: throw ProductFailure.uncertain
        }
        let decision = try review.assessLearning(context: context, currentSourceRevision: graph.sourceRevision,
            failureRef: event.occurrenceId, causeRef: event.causeId, purpose: purpose)
        let originals = Set(paths.compactMap { $0.evidenceRefs.last })
        let reviewed = Set(review.entries.map(\.evidenceRef))
        guard reviewed.isSubset(of: originals) else { throw ProductFailure.denied }
        try graph.check(current())
        if case .knownIssue = decision, reviewed != originals { return .hypothesis }
        return decision
    }

    // A gap is a request for evidence, never a verified failure. Findings are independent
    // observations supplied by the host. Even a covered round may contain failed checks.
    func reviewRound(_ snapshot: Snapshot, selectedDocument: (String) throws -> Selection,
                     plan: NextAction.Replan, observations: [NextAction.Replan.Finding],
                     after previous: NextAction.Replan.Round?, now: UInt64, limit: Int,
                     source: MeetingExtraction.HandoffSource = .report,
                     assignment: MeetingExtraction.OwnerAssignment? = nil) throws
        -> (handoff: MeetingExtraction.ReviewHandoff?, plan: NextAction.Replan.Exploration) {
        let context = snapshot.context
        try context.checkOrigin(workId: plan.workId, scopeRef: plan.scopeRef, revision: plan.revision)
        try ProductWire.bound(plan.requiredRefs.count <= 3 && observations.count <= 3)
        guard plan.authorized, plan.complete, plan.unresolved == nil, !snapshot.reminder.cancelled,
              let doc = snapshot.confirmedDocument, plan.targetRef == doc.documentId,
              plan.requiredRefs == ["title", "meetingDate", "revision"] else { throw ProductFailure.denied }
        let request = NextAction.Input(snapshotRef: plan.snapshotRef, targetRef: doc.documentId, coverage: "partial",
            evidenceRefs: observations.map(\.ref), cancelled: false, fulfilled: false, needsChoice: false,
            hasCandidate: false, remainingSteps: snapshot.wake.snapshot.remainingSteps,
            remainingMs: snapshot.route.remainingMs, capabilities: ["observe"])
        let result = try plan.explore(request, context: context, at: now, after: previous,
                                      observations: observations, limit: limit)
        guard case .reviewed(let round) = result else { return (nil, result) }
        guard case let .selected(input, output, target, _, _) = try readSelected(snapshot, selectedDocument: selectedDocument)
        else { throw ProductFailure.uncertain }
        let handoff = try MeetingExtraction.reviewHandoff(input, context: context, sourceRef: doc.documentId,
            currentRevision: doc.revision, requiredPages: [1: doc.summary], requiredEdition: target.requiredRevision,
            source: source, assignment: assignment)
        let passed = round.verified.filter { $0.outcome == .passed }.map(\.ref)
        if !passed.isEmpty {
            let selected = ProductContext(requestId: context.requestId, scopeRef: doc.scopeRef,
                                          workId: doc.workId, revision: doc.revision)
            do {
                _ = try MeetingExtraction.artifactEvidence(input, context: selected, receivedContext: context,
                    sourceRef: doc.documentId, requiredPages: [1: doc.summary],
                    requiredEdition: passed.contains("revision") ? target.requiredRevision : nil,
                    output: output, requiredFields: passed)
            } catch ProductFailure.unavailable {
                // A host assertion without a verifiable field cannot advance the review.
                throw ProductFailure.uncertain
            }
        }
        return (handoff, result)
    }

    // The host advances the generation on edits, revoked access or changes to source evidence.
    // Do not open documents or make provider calls while deciding which steps are eligible.
    func workflow(_ steps: [Step], generation: UInt64, parallelism: Int,
                  currentGeneration: @escaping @Sendable () throws -> UInt64,
                  selectedDocument: @escaping @Sendable (String, String) throws -> Selection) async throws -> [StepResult] {
        try ProductWire.require(generation > 0 && !steps.isEmpty && parallelism > 0)
        try ProductWire.bound(steps.count <= 32 && parallelism <= 32)
        var steps = steps
        var indices = [String: Int]()
        var parents = [UInt32]()
        var heldEffects = [Int: [String]]()
        for (index, step) in steps.enumerated() {
            let context = step.snapshot.context
            try context.validate()
            guard context.scopeRef == steps[0].snapshot.context.scopeRef else { throw ProductFailure.denied }
            if let effect = step.effect {
                guard var preflight = step.preflight else { throw ProductFailure.invalid }
                if let inspection = effect.inspection {
                    // Use the same restricted ledger both here and at the final command check.
                    preflight = try preflight.restricting(to: inspection.evidence)
                    steps[index].preflight = preflight
                }
                let (input, prior) = try effect.prepare(step.snapshot, ledger: preflight)
                steps[index].snapshot.reminder = input
                heldEffects[index] = prior
            } else if let preflight = step.preflight {
                steps[index].snapshot.reminder = try preflight.prepare(step.snapshot.reminder, context: context)
            }
            try ProductWire.bound(step.after.count <= 31)
            var mask: UInt32 = 0
            for work in step.after {
                guard ProductWire.identifier(work), let parent = indices[work],
                      mask & (1 << parent) == 0 else { throw ProductFailure.invalid }
                mask |= 1 << parent
            }
            guard indices.updateValue(index, forKey: context.workId) == nil else { throw ProductFailure.invalid }
            parents.append(mask)
        }
        try NextAction.ImpactIndex.validate(parents: parents)

        @Sendable func check() throws {
            guard !Task.isCancelled else { throw ProductFailure.cancelled }
            guard try currentGeneration() == generation else { throw ProductFailure.stale }
        }
        var results = Array(repeating: StepResult.blocked, count: steps.count)
        var finished: UInt32 = 0, passed: UInt32 = 0
        while finished.nonzeroBitCount < steps.count {
            try check()
            // Only collect one bounded wave. The result order never depends on task completion order.
            try await withThrowingTaskGroup(of: (Int, StepResult).self) { group in
                var slots = parallelism
                for index in steps.indices where finished & (1 << index) == 0 {
                    let step = steps[index]
                    if let prior = heldEffects[index] {
                        results[index] = .reviewPriorEffects(prior)
                        finished |= 1 << index
                        continue
                    }
                    // ExecLatch refuses a second send as soon as any delivery was accepted.
                    // Releasing a dependent read also needs a complete, unambiguous settlement.
                    if let ledger = step.preflight, Self.needsSettlement(step.snapshot.reminder, ledger: ledger) {
                        results[index] = .unsettledDeliveries(operationRef: ledger.operationRef)
                        finished |= 1 << index
                        continue
                    }
                    // A failed prerequisite can block a new read, but must not hide an older attempt.
                    let wake = step.snapshot.wake
                    let pending = ["started", "uncertain"].contains(step.snapshot.reminder.prior)
                    let terminal = wake.event.consumed || ["accepted", "cancel"].contains(wake.event.kind) ||
                        wake.snapshot.state == "done" || wake.snapshot.remainingSteps == 0
                    let resolving = wake.snapshot.operationRef != nil && wake.event.kind != "confirmed_absent"
                    let control = pending || terminal || resolving
                    if !control {
                        if parents[index] & ~finished != 0 { continue }
                        if parents[index] & ~passed != 0 {
                            finished |= 1 << index
                            continue
                        }
                    }
                    group.addTask {
                        try check()
                        var snapshot = step.snapshot
                        if !control {
                            if step.reentry == .unknown || step.reentry == .stalled {
                                return (index, .held(step.reentry))
                            }
                            if let prior = step.reuse, try !canReuse(prior, for: snapshot) {
                                return (index, .unverified)
                            }
                            if let proof = step.verification, try !proof.passes(for: snapshot) {
                                return (index, .unverified)
                            }
                            if let routing = step.routing {
                                snapshot.route = try RoutePolicy.decisionInput(snapshot.route,
                                    currentPolicyRef: routing.currentPolicyRef, importance: routing.importance,
                                    impact: routing.impact, explicitRemoteConsent: routing.explicitRemoteConsent)
                            }
                            if !step.requiredLater.isEmpty || step.serialRemainingMs != nil {
                                let budget: RoutePolicy.StageBudget
                                if let time = step.serialRemainingMs {
                                    budget = try RoutePolicy.reserving(step.requiredLater, for: snapshot.route,
                                                                       serialRemainingMs: time)
                                } else {
                                    budget = try RoutePolicy.reserving(step.requiredLater, for: snapshot.route)
                                }
                                guard case let .ready(route) = budget else { return (index, .deferredBudget(budget)) }
                                snapshot.route = route
                            }
                        }
                        let outcome = try preview(snapshot) { documentID in
                            guard !control else { throw ProductFailure.denied }
                            try check()
                            let document = try selectedDocument(step.snapshot.context.workId, documentID)
                            try check()
                            return document
                        }
                        try check()
                        let score = try step.evidence.map { try audit($0, for: snapshot) }
                        // A proposed reminder may be checked against a final connector conversion.
                        // Even a matching reservation neither sends nor releases a dependent step.
                        if let effect = step.effect, let inspection = effect.inspection,
                           case let .reviewed(_, next, gate) = outcome, gate.decision == "allow" {
                            guard next.intent == "propose", let score, score.verdict == "pass",
                                  score.accepted == 0 else { return (index, .unverified) }
                            guard let ledger = step.preflight, inspection.command.effect == effect.key else {
                                throw ProductFailure.denied
                            }
                            // Only a proposed reminder with a clean, empty receipt ledger reaches this step.
                            // A tool check here never models a file write or supplies its own policy.
                            let check = try ledger.inspectStep(snapshot.reminder, context: snapshot.context,
                                history: effect.history, command: inspection.command,
                                action: .tool(inspection.capability), stage: "reminder", policy: inspection.policy,
                                required: ["propose", "pass"], verified: [next.intent, score.verdict],
                                conflict: false, at: inspection.checkpoint)
                            guard check.pending.isEmpty else { throw ProductFailure.uncertain }
                            return (index, .checkedReminder(check.outcome, score))
                        }
                        return (index, .inspected(outcome, score))
                    }
                    slots -= 1
                    if slots == 0 { break }
                }
                for try await (index, result) in group {
                    results[index] = result
                    finished |= 1 << index
                    if result.releasesDependents { passed |= 1 << index }
                }
            }
        }
        try check()
        return results
    }
}
