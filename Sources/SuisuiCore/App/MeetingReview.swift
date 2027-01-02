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
    // The host allows only the existing local meeting fields. A provider update must not widen this list.
    var meetingGrants: [MeetingExtraction.ReviewSkill: MeetingExtraction.ReviewGrant] = [
        .meeting: .init(providerID: "local-extractor", providerVersion: "agents/extract_meeting/v1",
                        fields: ["title", "meetingDate", "revision"])
    ]
    var orchestrator = ProductPort<NextAction>()
    var harness = ProductPort<ExecutionCheck>()
    var evaluation = ProductPort<RunEvaluation>()

    init() {}

    // Capture the host's selection by value. Never resolve a changed summary under an old approval.
    struct Selection: Sendable, Equatable {
        let workId, scopeRef, revision, documentId, documentScope, summary: String
    }

    // Fixed by the host before the query. A new path to the same file is not confirmation.
    struct MeetingTarget: Sendable {
        enum Scope: Sendable, Equatable {
            case single(requiredPages: Set<Int>), mixed, unresolved
        }
        let path: EvidenceQuery.Binding
        let title, date: String
        // A requested document edition is independent of the host's snapshot revision.
        // Immutable artifact ID observed by the host, distinct from the printed edition.
        var artifactVersion: String?
        var requiredRevision: String?
        var scope: Scope = .unresolved
    }

    // A reference identifies a read, not its source. Capture the canonical ledger ID
    // and the scope at read time, independently for the trace and the receiver.
    struct Observation<Row: Sendable>: Sendable {
        let context: ProductContext
        let ledgerId, reference, operationRef, caseRef, runRef: String
        let complete: Bool
        let rows: [Row]
    }

    struct AuditEvidence: Sendable {
        let caseRef, runRef: String
        let expected: Int
        let trace: Observation<RunEvaluation.Attempt>
        let state: Observation<RunEvaluation.Receipt>
    }

    // The host records only transient failures of a read-only receipt lookup.
    // A deadline or exhausted budget retains the unresolved operation without scheduling work.
    struct FailedRead: Sendable {
        let context: ProductContext
        let operationRef: String
        let failedReads, attemptLimit, initialSeconds, capSeconds, minimumSeconds, remainingSeconds, sample: Int
    }

    struct Snapshot: Sendable {
        var context: ProductContext
        var wake: ResumePolicy.Input
        var query: EvidenceQuery.Input
        var confirmedDocument: Selection?
        var target: MeetingTarget?
        var route: RoutePolicy.Input
        var reminder: ExecutionCheck.Input
        var failedRead: FailedRead?
    }

    enum Outcome: Equatable, Sendable {
        case waiting(ResumePolicy.Output)
        case reconcile(scopeRef: String, workId: String, operationRef: String)
        case recheck(scopeRef: String, workId: String, operationRef: String, afterSeconds: Int?)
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
            if let failure = snapshot.failedRead {
                let origin = failure.context
                try context.checkOrigin(workId: origin.workId, scopeRef: origin.scopeRef, revision: origin.revision)
                guard context.requestId.utf8.elementsEqual(origin.requestId.utf8) else { throw ProductFailure.stale }
                // The transition already charged this lookup. Its delay applies to the
                // reserved request, not a second request after the transition.
                var lookup = wake.state
                lookup.remainingSteps = input.snapshot.remainingSteps
                let delay = try ResumePolicy.nextReadDelay(for: lookup, operationRef: failure.operationRef,
                    failedReads: failure.failedReads, attemptLimit: failure.attemptLimit,
                    initialSeconds: failure.initialSeconds, capSeconds: failure.capSeconds,
                    minimumSeconds: failure.minimumSeconds, remainingSeconds: failure.remainingSeconds,
                    sample: failure.sample)
                return .stop(.recheck(scopeRef: context.scopeRef, workId: context.workId,
                                      operationRef: reminder.operationRef, afterSeconds: delay))
            }
            return .stop(.reconcile(scopeRef: context.scopeRef, workId: context.workId, operationRef: reminder.operationRef))
        }
        guard snapshot.failedRead == nil else { throw ProductFailure.stale }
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
            if let target = snapshot.target {
                try target.path.validate()
                try ProductWire.require(target.path.edgeIds.count == 2 && target.path.evidenceRefs.count == 2)
                try ProductWire.require((1...256).contains(target.title.unicodeScalars.count)
                                        && ProductWire.utc(target.date + "T00:00:00Z"))
                if let edition = target.requiredRevision {
                    try ProductWire.require((1...256).contains(edition.unicodeScalars.count)
                        && !edition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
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

    // A prior review belongs to one visible history and one independently checked original.
    // This gate can veto reuse. The current selection and every v1 check still run afterwards.
    struct Reuse: Sendable {
        let validAt, knownAt: String
        let path: EvidenceQuery.Binding
        let graph: EvidenceQuery.Snapshot
        let currentGraph: @Sendable () throws -> EvidenceQuery.Snapshot
        let review: SenseLintReviewCore
        let source: SenseLintReviewCore.Snapshot
    }

    func canReuse(_ prior: Reuse, for snapshot: Snapshot) throws -> Bool {
        let context = snapshot.context, query = snapshot.query
        guard let target = snapshot.target, let selection = snapshot.confirmedDocument,
              graph.location == .local, ontology.location == .local else { throw ProductFailure.denied }
        try context.checkOrigin(workId: prior.graph.workId, scopeRef: prior.graph.scopeRef,
                                revision: prior.graph.revision)
        try context.checkOrigin(workId: query.startId, scopeRef: context.scopeRef, revision: query.sourceRevision)
        try ProductWire.require(ProductWire.utc(prior.knownAt) && prior.knownAt <= query.knownAt)
        try prior.path.validate()
        guard prior.path == target.path else { return false }
        guard query.knownAt == snapshot.wake.now else { throw ProductFailure.stale }
        let projection = try visibleQuery(query, context: context, forComparison: true)
        let diff = try EvidenceQuery.changes(projection, validAt: prior.validAt, knownAt: prior.knownAt,
            snapshot: prior.graph, currentSnapshot: prior.currentGraph)
        guard !diff.affectedTargets.contains(selection.documentId) else { return false }

        let vocabulary = SenseLintReviewCore.Vocabulary(namespace: "meetings", revision: "v1",
            subjectType: "request", rules: [.init(relation: "meeting_document", targetType: "document",
                                                 minCount: 1, maxCount: 1, minOrigins: 1)])
        let result = try prior.review.assess(prior.source, vocabulary: vocabulary, context: context,
            subject: context.workId, currentSourceRevision: context.revision, at: query.knownAt)
        guard result.status == "valid", prior.source.rows.count == 1, let row = prior.source.rows.first,
              result.typedFactIds == [row.fact.id], row.observedAt <= prior.knownAt,
              row.validFrom <= prior.knownAt, row.fact.target == selection.documentId,
              row.fact.evidenceRef == target.path.evidenceRefs.last else { return false }
        try prior.graph.check(prior.currentGraph())
        return true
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

    enum Reading {
        case stopped(Outcome)
        case selected(MeetingExtraction.Input, MeetingExtraction.Output, MeetingTarget, ResumePolicy.Output, String)
    }

    // Share selection, authorization and extraction. Only the ordinary preview may propose an action.
    func readSelected(_ snapshot: Snapshot, selectedDocument: (String) throws -> Selection) throws -> Reading {
        let wake: ResumePolicy.Output
        switch try prepare(snapshot) {
        case .stop(let outcome): return .stopped(outcome)
        case .ready(let ready): wake = ready
        }
        let context = snapshot.context
        let query = try visibleQuery(snapshot.query, context: context)
        let matches = try graph.call(query, context: context)
        guard matches.sourceRevision == context.revision else { throw ProductFailure.stale }
        // This adapter supplies only page 1. An apparent match cannot establish that
        // a summary covers all required pages or belongs to one meeting.
        let completeScope = snapshot.target?.scope == .single(requiredPages: [1])
        let facts = try matches.bindings.enumerated().map { index, binding in
            guard binding.edgeIds.count == 2, binding.evidenceRefs.count == 2 else { throw ProductFailure.invalid }
            return FactValidation.Fact(
                id: "path-\(index)", subject: context.workId, relation: "meeting_document",
                target: binding.targetId, targetType: "document",
                certainty: completeScope && snapshot.confirmedDocument?.documentId == binding.targetId
                    && snapshot.target?.path == binding ? "confirmed" : "inferred",
                evidenceRef: binding.evidenceRefs[1]
            )
        }
        let request = FactValidation.Input(packRef: "meetings/v1", subject: context.workId,
                                           coverage: matches.coverage, facts: facts)
        let resolution = try ontology.call(request, context: context)
        guard resolution.status == "valid" else { return .stopped(.unresolved(resolution)) }
        guard let selection = snapshot.confirmedDocument, let target = snapshot.target,
              resolution.candidates == [selection.documentId], !facts.isEmpty,
              facts.allSatisfy({ $0.target == selection.documentId }), snapshot.query.coverage == "complete",
              matches.coverage == "complete" else { throw ProductFailure.denied }

        // Rejoin each path to the authorized snapshot. The sets of IDs and references
        // alone cannot detect two rows exchanging their sources.
        let edges = Dictionary(uniqueKeysWithValues: query.edges.map { ($0.id, $0) })
        let observed = try matches.bindings.enumerated().map { index, path -> FactValidation.Fact in
            guard let first = edges[path.edgeIds[0]], let last = edges[path.edgeIds[1]],
                  first.source == context.workId, first.target == last.source,
                  first.evidenceRef == path.evidenceRefs[0] else { throw ProductFailure.denied }
            return .init(id: "path-\(index)", subject: first.source, relation: "meeting_document",
                         target: last.target, targetType: last.relation,
                         certainty: path == target.path ? "confirmed" : "inferred", evidenceRef: last.evidenceRef)
        }
        let confirmed = try FactValidation.confirmedFacts(for: request, output: resolution,
            observed: .init(packRef: "meetings/v1", subject: context.workId, coverage: query.coverage, facts: observed))
        guard confirmed.count == 1 else { throw ProductFailure.denied }

        // This preview only has a local text extractor. Do not grant it arbitrary provider access.
        let policy = snapshot.route
        guard policy.zone == "local_only", !policy.network, !policy.allowRemote,
              policy.task == "extract_meeting" else { throw ProductFailure.denied }
        let route = try router.call(policy, context: context)
        guard route.decision == "select" else { return .stopped(.unroutable(route)) }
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
        let input = MeetingExtraction.Input(sourceRef: id, pageBudget: 1, pages: [.init(page: 1, text: selection.summary)])
        guard agents.location == .local else { throw ProductFailure.denied }
        let approved = ProductContext(requestId: context.requestId, scopeRef: selection.scopeRef,
                                      workId: selection.workId, revision: selection.revision)
        let extracted = try MeetingExtraction.withApprovedReviewSkill(input, context: context,
            approvedContext: approved, sourceRef: current.documentId, requiredPages: [1: current.summary],
            skill: .meeting, providerID: provider.id, providerVersion: MeetingExtraction.schema,
            fields: MeetingExtraction.ReviewSkill.meeting.fields, grants: meetingGrants) {
                try agents.call($0, context: context)
            }
        guard extracted.sourceRef == id else { throw ProductFailure.denied }
        for field in extracted.fields {
            if field.field == "meetingDate" && field.value != target.date { throw ProductFailure.stale }
            if field.field == "title" && !field.value.utf8.elementsEqual(target.title.utf8) { throw ProductFailure.stale }
        }
        return .selected(input, extracted, target, wake, confirmed[0].evidenceRef)
    }

    func preview(_ snapshot: Snapshot, selectedDocument: (String) throws -> Selection) throws -> Outcome {
        let input: MeetingExtraction.Input, extracted: MeetingExtraction.Output, target: MeetingTarget
        let wake: ResumePolicy.Output, evidenceRef: String
        switch try readSelected(snapshot, selectedDocument: selectedDocument) {
        case .stopped(let outcome): return outcome
        case .selected(let source, let fields, let meeting, let state, let ref):
            (input, extracted, target, wake, evidenceRef) = (source, fields, meeting, state, ref)
        }
        let context = snapshot.context, reminder = snapshot.reminder, id = input.sourceRef
        if let edition = target.requiredRevision, let field = extracted.fields.first(where: { $0.field == "revision" }),
           !field.value.utf8.elementsEqual(edition.utf8) { throw ProductFailure.stale }
        // v1 ignores alternate headings and table columns. A local review may veto
        // completion, but a suggested date never fills a missing v1 field.
        let needsChoice: Bool
        if extracted.status == "complete",
           case .candidate(let date, _, _, _) = try MeetingExtraction.reviewMeetingDate(input, requiredPages: [1]) {
            needsChoice = date != target.date
        } else {
            needsChoice = true
        }
        // The host owns the business fact of receipt. A successful extraction alone never fulfils it.
        let next = try orchestrator.call(.init(
            snapshotRef: context.revision, targetRef: id, coverage: snapshot.query.coverage,
            evidenceRefs: [evidenceRef], cancelled: reminder.cancelled, fulfilled: reminder.fulfilled,
            needsChoice: needsChoice, hasCandidate: !extracted.fields.isEmpty,
            remainingSteps: wake.state.remainingSteps, remainingMs: snapshot.route.remainingMs,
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
        let trace = evidence.trace, state = evidence.state
        let operation = snapshot.reminder.operationRef
        guard evaluation.location == .local, trace.ledgerId != state.ledgerId else {
            throw ProductFailure.denied
        }
        func check<Row>(_ observation: Observation<Row>) throws {
            let origin = observation.context
            try snapshot.context.checkOrigin(workId: origin.workId, scopeRef: origin.scopeRef, revision: origin.revision)
            try ProductWire.require(ProductWire.identifier(observation.ledgerId))
            guard observation.operationRef.utf8.elementsEqual(operation.utf8),
                  observation.caseRef.utf8.elementsEqual(evidence.caseRef.utf8),
                  observation.runRef.utf8.elementsEqual(evidence.runRef.utf8) else { throw ProductFailure.denied }
        }
        try check(trace)
        try check(state)
        try snapshot.reminder.validate()
        if let pending = snapshot.wake.snapshot.operationRef, !pending.utf8.elementsEqual(operation.utf8) {
            throw ProductFailure.denied
        }
        // A complete read during an unresolved attempt cannot rule out a late commit.
        // Keep every receipt so duplicate or unauthorized effects still fail.
        var pending = snapshot.wake.snapshot.operationRef != nil || ["started", "uncertain"].contains(snapshot.reminder.prior)
        let event = snapshot.wake.event
        // A fresh receipt may retire the operation in this very step. The saved state
        // predates that event. A replayed notification cannot clear the pending flag.
        if pending, snapshot.reminder.prior == "accepted", event.kind == "accepted", !event.consumed {
            guard snapshot.reminder.now == snapshot.wake.now else { throw ProductFailure.stale }
            try ResumePolicy.validateInput(snapshot.wake)
            pending = false
        }
        if snapshot.reminder.prior == "accepted" && state.complete && state.rows.isEmpty {
            throw ProductFailure.invalid
        }
        let input = RunEvaluation.Input(caseRef: evidence.caseRef, runRef: evidence.runRef, operationRef: operation,
            traceRef: trace.reference, stateRef: state.reference, traceComplete: trace.complete,
            stateComplete: state.complete && !pending, expected: evidence.expected,
            attempts: trace.rows, receipts: state.rows)
        return try evaluation.call(input, context: snapshot.context)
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
