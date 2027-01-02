import Foundation

/// Local review of caller-selected text. No connector, model, DB, approval or write handle.
package enum BusinessReview {
    package static let maxBytes = ProductWire.maxBytes

    struct Source: Codable {
        var id: String
        let role: String
        var subject, format, revision: String?
    }

    struct Snapshot: Codable {
        var revision, currentRevision, policyRef: String
    }

    struct Original: Codable {
        var source, role, origin, authority, revision, value, target: String
    }

    struct Handoff: Codable {
        var target, runRef, revision: String
        var previous, restored: ResumePolicy.State
    }

    struct Request: Codable {
        let task: String
        var request: String
        var docs: [String]
        var target, coverage: String
        var sources: [Source]
        var date, edition, operation: String?
        var verification: EvalFolioVerification.Request?
        var ledger: RunEvaluation.Input?
        var due: String?
        var snapshot: Snapshot?
        var originals: [Original]?
        var handoff: Handoff?
        var ledgerRevision: String?
        var decisions: DecisionLog?
        var deliverableVersion: String?
        var traceRun: String?
    }

    struct Result: Codable {
        let outcome, next, gate, gateReason, audit: String
        let complete: Bool
        let owner: String?
        let wakeAt, wakeRequest: String?
        let operation: String?
        let missing: [String]
        var recovered: ResumePolicy.State?
        var decisions: DecisionReport?
        var deliverable: Deliverable?
        var trace: Trace?
    }

    struct Rule: Codable {
        enum Operation: String, Codable {
            case meeting, edition, agreement, mass, sum, interval, difference, verification, settlement
        }

        let operation: Operation
        let roles: [String]
        let reportFields: [String]
        let finishedOutcome: String?
        let columns: [String: String]
        let owner: String
        let identity: String?
        let repeated, approval: Bool?
    }

    // Rules are a versioned part of the package. Input selects a rule, never a handler or permission.
    static func rule(for task: String) throws -> Rule {
        guard let url = Bundle.module.url(forResource: "business-rules", withExtension: "json") else {
            throw ProductFailure.unavailable
        }
        let rules = try ProductWire.decode([String: Rule].self, from: Data(contentsOf: url))
        guard let rule = rules[task] else { throw ProductFailure.unsupported }
        try ProductWire.require(!rule.roles.isEmpty && Set(rule.roles).count == rule.roles.count &&
            rule.roles.allSatisfy(ProductWire.identifier) && ProductWire.identifier(rule.owner))
        return rule
    }

    struct Finding {
        enum State { case matched, missing, difference, proposal, pending }
        let outcome: String
        let state: State
        let operation: String?
        let facts: [String: String]

        init(_ outcome: String, _ state: State, operation: String? = nil, facts: [String: String] = [:]) {
            self.outcome = outcome
            self.state = state
            self.operation = operation
            self.facts = facts
        }
    }

    package static func review(_ data: Data) throws -> Data {
        try ProductWire.encode(assess(ProductWire.decode(Request.self, from: data), at: Date()))
    }

    static func assess(_ request: Request, at time: Date) throws -> Result {
        if let version = request.deliverableVersion, version != Deliverable.version {
            throw ProductFailure.unsupported
        }
        var events: [Trace.Event]?
        if let run = request.traceRun {
            try ProductWire.require(ProductWire.identifier(run) && request.deliverableVersion != nil)
            events = []
        }
        var input = request
        let rule = try rule(for: input.task)
        try ProductWire.require((1...1024).contains(input.request.utf8.count))
        try ProductWire.bound(input.docs.count <= 64)
        try ProductWire.require(ProductWire.identifier(input.target))
        if let date = input.date { try ProductWire.require(ProductWire.utc(date + "T00:00:00Z")) }
        if let edition = input.edition { try ProductWire.require(ProductWire.identifier(edition)) }
        if rule.operation != .settlement { try ProductWire.require(input.ledger == nil && input.operation == nil) }
        if rule.operation != .verification { try ProductWire.require(input.verification == nil) }
        if input.originals != nil { try ProductWire.require(rule.identity != nil) }
        if input.ledgerRevision != nil { try ProductWire.require(input.handoff != nil && input.ledger != nil) }
        if let saved = input.handoff {
            try ProductWire.require(rule.operation == .settlement && input.due == nil &&
                ProductWire.identifier(saved.runRef) && input.snapshot != nil)
            try ResumePolicy.validateHandoff(previous: saved.previous, restored: saved.restored)
            guard saved.revision == input.snapshot?.revision,
                  input.ledger == nil || input.ledgerRevision == saved.revision,
                  saved.target == input.target, saved.restored.operationRef == input.operation,
                  saved.restored.state == "reconciling" || saved.restored.state == "awaiting_result",
                  input.ledger == nil || input.ledger?.runRef == saved.runRef else { throw ProductFailure.stale }
        }
        let now = time.ISO8601Format()
        let expires = time.addingTimeInterval(60).ISO8601Format()
        let local = rule.operation.rawValue
        // An eligibility check, not a latency or model-quality forecast.
        let route = try RoutePolicy.deterministic(.init(task: input.task, locale: "ja", policyRef: input.snapshot?.policyRef ?? "rules-v1",
            zone: "local_only", network: false, allowRemote: false, ambiguous: false,
            remainingMs: 1, remainingCost: 0, minimumBps: 0, now: now, validUntil: expires,
            candidates: [.init(id: local, local: true, requiresNetwork: false, allowsLocalData: true,
                ready: true, eligible: true, maxCost: 0, expectedCost: 0, p95Ms: 0,
                qualityBps: 0, calibrationRef: "local-rule")]), registered: [local], currentPolicyRef: "rules-v1")
        guard route.decision == "select", route.selectedId == local else { throw ProductFailure.unavailable }

        events?.append(.init(stage: "route", value: local))
        let count = input.docs.count
        let repeated = rule.repeated == true
        try ProductWire.require(repeated ? rule.roles.count == 1 : count <= rule.roles.count)
        let roles = repeated ? (0..<max(count, 1)).map { rule.roles[0] + "-\($0)" } : rule.roles
        let origins = input.sources.map(\.id)
        try ProductWire.require(origins.count == count && origins.allSatisfy(ProductWire.identifier))
        for (index, source) in input.sources.enumerated() {
            guard source.role == rule.roles[repeated ? 0 : index] else { throw ProductFailure.denied }
            if let revision = source.revision {
                try ProductWire.require(input.originals != nil && ProductWire.identifier(revision))
            }
            input.docs[index] = try normalize(input.docs[index], source: source, rule: rule)
            events?.append(.init(stage: "read." + source.role, value: source.id))
            if source.subject != nil || rule.operation == .sum {
                guard source.subject == input.target else { throw ProductFailure.denied }
            }
        }
        let coverage = input.coverage
        let edges = input.docs.indices.flatMap { i -> [EvidenceQuery.Edge] in
            let node = "thread-\(i)"
            return [
                .init(id: "source-\(i)", source: "request", target: node, relation: "thread",
                      evidenceRef: origins[i], visible: true, validFrom: now, knownFrom: now),
                .init(id: "document-\(i)", source: node, target: roles[i], relation: "document",
                      evidenceRef: origins[i], visible: true, validFrom: now, knownFrom: now)
            ]
        }
        let query = EvidenceQuery.Input(pattern: "request_documents", startId: "request", sourceRevision: input.snapshot?.revision ?? "read",
            validAt: now, knownAt: now, coverage: coverage, maxDepth: 2, maxEdges: 128, limit: 64, edges: edges)
        let covered = try EvidenceQuery.covers(query, required: roles,
            currentRevision: input.snapshot?.currentRevision ?? "read")
        events?.append(.init(stage: "coverage", value: covered ? "complete" : "partial"))
        let finding: Finding
        if rule.operation == .settlement {
            // Never drop the host's original operation ID on a partial or empty lookup.
            finding = try settlement(input, covered: covered)
            events?.append(.init(stage: "inspect", value: input.task))
        } else if !covered || (rule.operation != .sum && Set(origins).count != count) {
            finding = Finding("incomplete", .missing)
            events?.append(.init(stage: "withhold", value: input.task))
        } else {
            finding = try compare(input, rule: rule, origins: origins)
            events?.append(.init(stage: "inspect", value: input.task))
        }
        var result = try resolve(finding, rule: rule, request: input, covered: covered, now: now, events: &events)
        if request.deliverableVersion != nil {
            // Bind the caller's original export, before TSV normalization.
            let report = try Deliverable(request: request, result: result, facts: finding.facts)
            result.deliverable = report
            if let run = request.traceRun, let events {
                result.trace = Trace(runRef: run, inputSHA256: report.inputSHA256, task: input.task,
                                     target: input.target, events: events)
            }
        }
        return result
    }

    private static func resolve(_ finding: Finding, rule: Rule, request: Request,
                                covered: Bool, now: String, events: inout [Trace.Event]?) throws -> Result {
        let conflict = finding.state == .difference
        let pending = finding.state == .pending
        let missing = finding.state == .missing
        let op = finding.operation ?? request.task
        let required = ["coverage", "result"]
        var verified = covered ? ["coverage"] : []
        if finding.state == .matched || finding.state == .proposal { verified.append("result") }

        // Statements about another system are observations, not independent approvals or receipts.
        let delivery = rule.operation == .settlement
        var audit = request.ledger ?? RunEvaluation.Input(caseRef: request.target, runRef: "read", operationRef: op,
            traceRef: "local", stateRef: "reported", traceComplete: !delivery,
            stateComplete: !delivery, expected: delivery ? 1 : 0, attempts: [], receipts: [])
        if pending { audit.stateComplete = false }
        let score = try RunEvaluation.evaluate(audit)
        events?.append(.init(stage: "audit", value: score.verdict))
        let checked = try RunEvaluation.completed(audit, required: required, verified: verified, conflict: conflict)
        let matched = checked && finding.state == .matched
        // A partial delivery or missing submission also produces a proposal. Those
        // facts call for follow-up, not a personal decision or an approval.
        let approvalReady = rule.approval == true && finding.state == .proposal
        let decisions = try request.decisions?.review(request, now: now, eligible: covered && (matched || approvalReady))
        let complete = matched && (decisions?.resolved ?? true)
        let observe = decisions?.verify.isEmpty == false
        let waiting = decisions?.open.isEmpty == false
        let ask = decisions?.ask.isEmpty == false
        let prior = pending ? "uncertain" : (delivery && score.accepted > 0 ? "accepted" : "none")
        let command = ExecutionCheck.Input(operationRef: op, commandRef: request.task, policyRef: "read",
            factsRef: "selected", now: now, allowed: approvalReady && (decisions?.resolved ?? true),
            cancelled: false, fulfilled: complete, remainingAttempts: 1, prior: prior)
        let gate: ExecutionCheck.Output
        if let saved = request.handoff, let snapshot = request.snapshot {
            let context = ProductContext(requestId: saved.runRef, scopeRef: saved.target, workId: request.task,
                                         revision: snapshot.currentRevision)
            let key = ExecutionCheck.EffectKey(scopeRef: context.scopeRef, workId: context.workId,
                causeRef: saved.runRef, effectRef: op, targetRef: request.target, targetRevision: saved.revision)
            // The carried attempt stays unknown until this very receipt is corroborated.
            let carried = ExecutionCheck.EffectHistory.Entry(key: key, operationRef: op, attemptRef: op, state: .unknown)
            let accepted = ExecutionCheck.EffectHistory.Entry(key: key, operationRef: op, attemptRef: op, state: .accepted)
            let history = ExecutionCheck.EffectHistory(key: key, revision: context.revision, observedAt: now,
                policyRef: command.policyRef, authorized: true, complete: covered && audit.stateComplete,
                entries: prior == "accepted" ? [accepted] : [], origin: .resuming([carried]))
            let ledger = ExecutionCheck.Preflight(scopeRef: context.scopeRef, workId: context.workId,
                revision: context.revision, operationRef: op, observedAt: now, complete: audit.traceComplete,
                attempts: [], confirmedApproval: nil)
            gate = try ExecutionCheck.review(command, context: context, ledger: ledger, effect: key,
                history: history, required: required, verified: verified, conflict: conflict).output
        } else {
            gate = try ExecutionCheck.review(command, required: required, verified: verified, conflict: conflict)
        }
        events?.append(.init(stage: "gate", value: gate.decision))
        let next = try NextAction.review(.init(snapshotRef: "read", targetRef: request.task,
            coverage: missing || observe ? "partial" : "complete", evidenceRefs: covered ? ["selected"] : [],
            cancelled: false, fulfilled: complete, needsChoice: waiting,
            hasCandidate: !missing, remainingSteps: 1, remainingMs: 1,
            capabilities: ask ? ["observe", "propose", "ask"] : ["observe", "propose"],
            pendingOperation: pending ? op : nil), required: required, verified: verified, conflicting: conflict)
        events?.append(.init(stage: "plan", value: next.intent))
        guard next.intent != "finish" || complete, gate.decision != "allow" else { throw ProductFailure.denied }
        var outstanding = required.filter { !verified.contains($0) }
        if waiting { outstanding.append("decision") }
        if observe { outstanding.append("verification") }
        if gate.decision == "reapprove" { outstanding.append("approval") }
        var wake, wakeRequest: String?
        if let due = request.due {
            try ProductWire.require(ProductWire.utc(due))
            if !complete && !waiting {
                let step = try ResumePolicy.exception(.init(
                    snapshot: .init(state: "waiting", remainingSteps: 1, wakeAt: due, operationRef: pending ? op : nil),
                    event: .init(id: "wake", kind: "wake", consumed: false), now: now),
                    owner: rule.owner, reason: request.task, due: due)
                wake = step.state.wakeAt
                wakeRequest = step.request
            }
        }
        var recovered: ResumePolicy.State?
        if let saved = request.handoff {
            // Only independently confirmed acceptance retires an operation. A review consumes
            // no retries, including on duplicate receipts, missing records and partial reads.
            recovered = saved.restored
            if matched {
                let event = ResumePolicy.Event(id: "receipt", kind: "accepted", consumed: false, operationRef: op)
                let step = try ResumePolicy.evaluate(.init(snapshot: saved.restored, event: event, now: now))
                guard step.request == "none", step.state.operationRef == nil else { throw ProductFailure.denied }
                recovered = step.state
            }
        }
        return Result(outcome: finding.outcome, next: next.intent, gate: gate.decision, gateReason: gate.reason,
            audit: score.verdict, complete: complete, owner: complete ? nil : rule.owner, wakeAt: wake,
            wakeRequest: wakeRequest, operation: finding.operation, missing: outstanding, recovered: recovered,
            decisions: decisions)
    }
}
