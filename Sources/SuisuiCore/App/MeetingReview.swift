import Foundation

/// Read-only host composition. No product can open a document, issue an approval or send a reminder.
struct MeetingReview: Sendable {
    var loop = ProductPort<ResumePolicy>()
    // Only the built-in kernel can share an index. A registered v1 port owns both lookups.
    private var graphAdapter: ProductPort<EvidenceQuery>?
    var graph: ProductPort<EvidenceQuery> {
        get { graphAdapter ?? ProductPort() }
        set { graphAdapter = newValue }
    }
    var ontology = ProductPort<FactValidation>()
    var router = ProductPort<RoutePolicy>()
    var agents = ProductPort<MeetingExtraction>()
    var orchestrator = ProductPort<NextAction>()
    var harness = ProductPort<ExecutionCheck>()
    var evaluation = ProductPort<RunEvaluation>()

    init() {}

    // Capture the host's selection by value. Never resolve a changed summary under an old approval.
    struct Selection: Sendable, Equatable {
        let workId, scopeRef, revision, documentId, documentScope, summary: String
    }

    // Capture the observation's origin when reading the ledger, before choosing a review to audit.
    struct AuditEvidence: Sendable {
        let workId, scopeRef, revision: String
        var input: RunEvaluation.Input
    }

    struct Snapshot: Sendable {
        var context: ProductContext
        var wake: ResumePolicy.Input
        var query: EvidenceQuery.Input
        var confirmedDocument: Selection?
        var route: RoutePolicy.Input
        var reminder: ExecutionCheck.Input
    }

    enum Outcome: Equatable, Sendable {
        case waiting(ResumePolicy.Output)
        case reconcile(scopeRef: String, workId: String, operationRef: String)
        case unresolved(FactValidation.Output)
        case unroutable(RoutePolicy.Output)
        case reviewed(MeetingExtraction.Output, NextAction.Output, ExecutionCheck.Output)
    }

    private enum Preparation {
        case stop(Outcome)
        case ready(ResumePolicy.Output)
    }

    private func prepare(_ snapshot: Snapshot) throws -> Preparation {
        guard loop.location == .local, graph.location == .local, ontology.location == .local,
              router.location == .local, agents.location == .local, orchestrator.location == .local,
              harness.location == .local else { throw ProductFailure.denied }
        let context = snapshot.context
        let reminder = snapshot.reminder
        var input = snapshot.wake
        guard reminder.now == input.now else { throw ProductFailure.stale }
        if let operation = input.snapshot.operationRef, operation != reminder.operationRef {
            throw ProductFailure.denied
        }
        // An attempt may have started after the last saved loop state. Preserve it even on cancellation.
        let pending = ["started", "uncertain"].contains(reminder.prior)
        if pending { input.snapshot.operationRef = reminder.operationRef }
        let wake = try loop.call(input, context: context)
        guard pending == (wake.state.operationRef != nil) else { throw ProductFailure.stale }
        if !input.event.consumed {
            if input.event.kind == "accepted", reminder.prior != "accepted" { throw ProductFailure.stale }
            if input.event.kind == "confirmed_absent", reminder.prior != "not_started" { throw ProductFailure.stale }
        }
        if wake.request == "none" {
            if pending, !input.event.consumed, input.event.kind != "cancel",
               !["done", "paused"].contains(input.snapshot.state), input.snapshot.remainingSteps > 0 {
                throw ProductFailure.denied
            }
            return .stop(.waiting(wake))
        }
        // An attempt can outlive the document or the task. Resolve it without reading either again.
        if pending {
            guard wake.request == "reconcile", input.snapshot.state != "paused",
                  wake.state.operationRef == reminder.operationRef else {
                throw ProductFailure.stale
            }
            let check = try harness.call(reminder, context: context)
            let next = try orchestrator.call(.init(
                snapshotRef: context.revision, targetRef: reminder.operationRef, coverage: "unknown",
                evidenceRefs: [], cancelled: reminder.cancelled, fulfilled: reminder.fulfilled,
                needsChoice: false, hasCandidate: false, remainingSteps: wake.state.remainingSteps,
                remainingMs: 0, capabilities: [], pendingOperation: reminder.operationRef
            ), context: context)
            guard check.decision == "reconcile", next.intent == "reconcile",
                  check.operationRef == reminder.operationRef, next.targetRef == reminder.operationRef else {
                throw ProductFailure.denied
            }
            return .stop(.reconcile(scopeRef: context.scopeRef, workId: context.workId, operationRef: reminder.operationRef))
        }
        guard snapshot.query.sourceRevision == context.revision,
              snapshot.query.knownAt == snapshot.wake.now, snapshot.route.now == snapshot.wake.now else {
            throw ProductFailure.stale
        }
        guard snapshot.query.startId == context.workId, !snapshot.reminder.cancelled,
              !snapshot.wake.event.consumed, snapshot.wake.event.kind != "cancel",
              snapshot.wake.snapshot.state != "done", wake.state.operationRef == nil else {
            throw ProductFailure.denied
        }
        // The selection establishes certainty for SenseLint. Check it before asserting any fact.
        if let selection = snapshot.confirmedDocument {
            try context.checkOrigin(workId: selection.workId, scopeRef: selection.scopeRef, revision: selection.revision)
            try ProductWire.require(ProductWire.identifier(selection.documentId))
        }
        return .ready(wake)
    }

    private func visibleQuery(_ input: EvidenceQuery.Input, context: ProductContext,
                              forComparison: Bool = false) throws -> EvidenceQuery.Input {
        var query = input
        // Validate the whole snapshot before projection. A hidden duplicate must not shadow a visible ID.
        let hasHidden = query.edges.contains(where: { !$0.visible })
        // Only an unprojected, embedded single read has no intervening callback before validation.
        if hasHidden || forComparison || graphAdapter != nil {
            try query.validate()
            _ = try ProductWire.encode(ProductWire.Request(schema: EvidenceQuery.schema,
                requestId: context.requestId, scopeRef: context.scopeRef, workId: context.workId,
                revision: context.revision, input: query))
            try ProductWire.require(Set(query.edges.map(\.id)).count == query.edges.count)
            for edge in query.edges {
                if let end = edge.validTo { try ProductWire.require(edge.validFrom < end) }
                if let end = edge.knownTo { try ProductWire.require(edge.knownFrom < end) }
            }
            if hasHidden { query.edges.removeAll { !$0.visible } }
        }
        return query
    }

    /// The host must recheck current access to every projected edge, including for a historical read.
    func compareEvidence(in snapshot: Snapshot, knownAt earlier: String,
                         authorize: ([EvidenceQuery.Edge]) throws -> ProductContext) throws
        -> (current: EvidenceQuery.Output, previous: EvidenceQuery.Output) {
        guard case .ready = try prepare(snapshot) else { throw ProductFailure.denied }
        return try compareEvidence(snapshot.query, context: snapshot.context, knownAt: earlier, authorize: authorize)
    }

    // Explicit board reads have no reminder or loop state. Only the read-only graph step is shared.
    func compareEvidence(_ input: EvidenceQuery.Input, context: ProductContext, knownAt earlier: String,
                         authorize: ([EvidenceQuery.Edge]) throws -> ProductContext) throws
        -> (current: EvidenceQuery.Output, previous: EvidenceQuery.Output) {
        guard graph.location == .local else { throw ProductFailure.denied }
        try context.validate()
        try context.checkOrigin(workId: input.startId, scopeRef: context.scopeRef, revision: input.sourceRevision)
        try ProductWire.require(ProductWire.utc(earlier) && earlier <= input.knownAt)
        // Bound the snapshot before asking the host to check access. UTC timestamps have fixed width.
        let query = try visibleQuery(input, context: context, forComparison: true)
        func recheck() throws {
            let fresh = try authorize(query.edges)
            try context.checkOrigin(workId: fresh.workId, scopeRef: fresh.scopeRef, revision: fresh.revision)
        }
        try recheck()
        let pair: (EvidenceQuery.Output, EvidenceQuery.Output)
        if let graphAdapter {
            let current = try graphAdapter.call(query, context: context)
            try recheck()
            var past = query
            past.knownAt = earlier
            pair = (current, try graphAdapter.call(past, context: context))
        } else {
            pair = try EvidenceQuery.evaluatePair(query, knownAt: earlier)
        }
        try recheck()
        return pair
    }

    func preview(_ snapshot: Snapshot, selectedDocument: (String) throws -> Selection) throws -> Outcome {
        let wake: ResumePolicy.Output
        switch try prepare(snapshot) {
        case .stop(let outcome): return outcome
        case .ready(let ready): wake = ready
        }
        let context = snapshot.context
        let reminder = snapshot.reminder
        let query = try visibleQuery(snapshot.query, context: context)
        let matches = try graph.call(query, context: context)
        guard matches.sourceRevision == context.revision else { throw ProductFailure.stale }
        let facts = try matches.bindings.enumerated().map { index, binding in
            guard binding.edgeIds.count == 2, binding.evidenceRefs.count == 2 else { throw ProductFailure.invalid }
            return FactValidation.Fact(
                id: "path-\(index)", subject: context.workId, relation: "meeting_document",
                target: binding.targetId, targetType: "document",
                certainty: snapshot.confirmedDocument?.documentId == binding.targetId ? "confirmed" : "inferred",
                evidenceRef: binding.evidenceRefs[1]
            )
        }
        let resolution = try ontology.call(.init(packRef: "meetings/v1", subject: context.workId,
                                                coverage: matches.coverage, facts: facts), context: context)
        guard resolution.status == "valid" else { return .unresolved(resolution) }
        guard let selection = snapshot.confirmedDocument, resolution.candidates == [selection.documentId], !facts.isEmpty,
              facts.allSatisfy({ $0.target == selection.documentId }), snapshot.query.coverage == "complete",
              matches.coverage == "complete" else { throw ProductFailure.denied }

        // This preview only has a local text extractor. Do not grant it arbitrary provider access.
        let policy = snapshot.route
        guard policy.zone == "local_only", !policy.network, !policy.allowRemote,
              policy.task == "extract_meeting" else { throw ProductFailure.denied }
        let route = try router.call(policy, context: context)
        guard route.decision == "select" else { return .unroutable(route) }
        let providers = policy.candidates.filter { $0.id == "local-extractor" }
        guard route.selectedId == "local-extractor", providers.count == 1, let provider = providers.first,
              provider.local, !provider.requiresNetwork, provider.allowsLocalData, provider.ready, provider.eligible,
              route.calibrationRef == provider.calibrationRef else { throw ProductFailure.denied }

        let id = selection.documentId
        let current = try selectedDocument(id)
        try context.checkOrigin(workId: current.workId, scopeRef: current.scopeRef, revision: current.revision)
        guard current.documentId.utf8.elementsEqual(id.utf8), current.documentScope == selection.documentScope,
              current.summary.utf8.elementsEqual(selection.summary.utf8) else {
            throw ProductFailure.stale
        }
        let summary = selection.summary
        let extracted = try agents.call(.init(sourceRef: id, pageBudget: 1, pages: [.init(page: 1, text: summary)]),
                                        context: context)
        guard extracted.sourceRef == id else { throw ProductFailure.denied }
        // The host owns the business fact of receipt. A successful extraction alone never fulfils it.
        let next = try orchestrator.call(.init(
            snapshotRef: context.revision, targetRef: id, coverage: matches.coverage,
            evidenceRefs: resolution.evidenceRefs, cancelled: reminder.cancelled, fulfilled: reminder.fulfilled,
            needsChoice: extracted.status != "complete", hasCandidate: !extracted.fields.isEmpty,
            remainingSteps: wake.state.remainingSteps, remainingMs: policy.remainingMs,
            capabilities: ["observe", "ask", "propose"]
        ), context: context)
        let check = try harness.call(reminder, context: context)
        guard check.operationRef == reminder.operationRef, next.targetRef == id,
              next.intent != "reconcile", check.decision != "reconcile"
        else { throw ProductFailure.denied }
        return .reviewed(extracted, next, check)
    }

    // A missing evaluation must not block a preview. The caller supplies independent observations.
    func audit(_ evidence: AuditEvidence, for snapshot: Snapshot) throws -> RunEvaluation.Output {
        guard evaluation.location == .local,
              evidence.input.operationRef.utf8.elementsEqual(snapshot.reminder.operationRef.utf8) else {
            throw ProductFailure.denied
        }
        try snapshot.context.checkOrigin(workId: evidence.workId, scopeRef: evidence.scopeRef, revision: evidence.revision)
        return try evaluation.call(evidence.input, context: snapshot.context)
    }
}

extension ProductContext {
    // A Unicode-equivalent spelling of an ASCII ID must not cross a work or scope boundary.
    func checkOrigin(workId: String, scopeRef: String, revision: String) throws {
        guard self.workId.utf8.elementsEqual(workId.utf8), self.scopeRef.utf8.elementsEqual(scopeRef.utf8) else {
            throw ProductFailure.denied
        }
        guard self.revision.utf8.elementsEqual(revision.utf8) else { throw ProductFailure.stale }
    }
}
