// Opt-in local reads. A completion can release another read, never a write or an approval.
extension MeetingReview {
    struct Step: Sendable {
        var snapshot: Snapshot
        let after: [String]  // Work IDs in this scope, declared before their consumers.
        var evidence: AuditEvidence?
        // Host observations for resumed work, corrected artifacts and a shared budget.
        var preflight: ExecutionCheck.Preflight?
        var reentry: ResumePolicy.Reentry = .none
        var verification: Verification?
        var requiredLater: [RoutePolicy.Input] = []
    }

    struct Verification: Sendable {
        let request: EvalFolioVerification.Request
        // Pinned by the scorer when reading the report, independently of today's graph.
        let scoredVersions: [String: String]  // Report artifact ID to immutable version.
        let recorded, current: [String: EvidenceQuery.Provenance]  // Keyed by required branch.

        func passes(for snapshot: Snapshot) throws -> Bool {
            let context = snapshot.context
            guard request.scopeRef == context.scopeRef else { throw ProductFailure.denied }
            let score = try EvalFolioVerification.score(request)
            guard score.verdict == .pass else { return false }
            // A pass from another report, even in the same scope, proves nothing about this work.
            let requirements = Dictionary(uniqueKeysWithValues: request.required.map { ($0.branchRef, $0) })
            for check in request.checks {
                let branch = check.branchRef
                try EvidenceQuery.verifyProvenance(recorded[branch], current: current[branch])
                guard let proof = current[branch] else { throw ProductFailure.uncertain }
                let origin = proof.snapshot
                try context.checkOrigin(workId: origin.workId, scopeRef: origin.scopeRef, revision: origin.revision)
                let id = proof.report.artifactId
                guard let version = scoredVersions[id] else { throw ProductFailure.uncertain }
                try ProductWire.require(ProductWire.identifier(version))
                guard let selected = snapshot.confirmedDocument,
                      origin.startId == context.workId, origin.sourceRevision == context.revision,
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
        case held(ResumePolicy.Reentry)
        case unverified
        case deferredBudget(RoutePolicy.StageBudget)
        case inspected(Outcome, RunEvaluation.Output?)

        var releasesDependents: Bool {
            guard case let .inspected(.reviewed(_, next, gate), score) = self else { return false }
            return next.intent == "finish" && gate.decision == "deny" &&
                (gate.reason == "fulfilled" || gate.reason == "already_accepted") && score?.verdict == "pass"
        }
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
        for (index, step) in steps.enumerated() {
            let context = step.snapshot.context
            try context.validate()
            guard context.scopeRef == steps[0].snapshot.context.scopeRef else { throw ProductFailure.denied }
            if let preflight = step.preflight {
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
                    // ExecLatch refuses a second send as soon as any delivery was accepted.
                    // Releasing a dependent read also needs a complete, unambiguous settlement.
                    if let ledger = step.preflight, step.snapshot.reminder.prior == "accepted",
                       !ledger.complete || ledger.attempts.filter({ $0 != .confirmedAbsent }) != [.accepted] {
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
                            if let proof = step.verification, try !proof.passes(for: snapshot) {
                                return (index, .unverified)
                            }
                            if !step.requiredLater.isEmpty {
                                let budget = try RoutePolicy.reserving(step.requiredLater, for: snapshot.route)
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
