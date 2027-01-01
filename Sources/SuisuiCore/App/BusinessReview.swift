import Foundation

/// Local review of caller-selected text. No connector, model, DB, approval or write handle.
package enum BusinessReview {
    package static let maxBytes = ProductWire.maxBytes

    struct Source: Codable {
        var id: String
        let role: String
        var subject: String?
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
    }

    struct Result: Codable {
        let outcome, next, gate, gateReason, audit: String
        let complete: Bool
        let owner: String?
        let wakeAt, wakeRequest: String?
        let operation: String?
        let missing: [String]
    }

    struct Rule: Codable {
        enum Operation: String, Codable {
            case meeting, edition, agreement, mass, sum, interval, difference, verification, settlement
        }

        let operation: Operation
        let roles: [String]
        let owner: String
        let identity: String?
        let repeated, approval: Bool?
    }

    // Rules are a versioned part of the package. Input selects a rule, never a handler or permission.
    private static func rule(for task: String) throws -> Rule {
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

        init(_ outcome: String, _ state: State, operation: String? = nil) {
            self.outcome = outcome
            self.state = state
            self.operation = operation
        }
    }

    package static func review(_ data: Data) throws -> Data {
        try ProductWire.encode(assess(ProductWire.decode(Request.self, from: data), at: Date()))
    }

    static func assess(_ input: Request, at time: Date) throws -> Result {
        let rule = try rule(for: input.task)
        try ProductWire.require((1...1024).contains(input.request.utf8.count))
        try ProductWire.bound(input.docs.count <= 64)
        try ProductWire.require(ProductWire.identifier(input.target))
        if let date = input.date { try ProductWire.require(ProductWire.utc(date + "T00:00:00Z")) }
        if let edition = input.edition { try ProductWire.require(ProductWire.identifier(edition)) }
        if rule.operation != .settlement { try ProductWire.require(input.ledger == nil && input.operation == nil) }
        if rule.operation != .verification { try ProductWire.require(input.verification == nil) }
        let now = time.ISO8601Format()
        let expires = time.addingTimeInterval(60).ISO8601Format()
        let local = rule.operation.rawValue
        // An eligibility check, not a latency or model-quality forecast.
        let route = try RoutePolicy.deterministic(.init(task: input.task, locale: "ja", policyRef: "rules-v1",
            zone: "local_only", network: false, allowRemote: false, ambiguous: false,
            remainingMs: 1, remainingCost: 0, minimumBps: 0, now: now, validUntil: expires,
            candidates: [.init(id: local, local: true, requiresNetwork: false, allowsLocalData: true,
                ready: true, eligible: true, maxCost: 0, expectedCost: 0, p95Ms: 0,
                qualityBps: 0, calibrationRef: "local-rule")]), registered: [local])
        guard route.decision == "select", route.selectedId == local else { throw ProductFailure.unavailable }

        let count = input.docs.count
        let repeated = rule.repeated == true
        try ProductWire.require(repeated ? rule.roles.count == 1 : count <= rule.roles.count)
        let roles = repeated ? (0..<max(count, 1)).map { rule.roles[0] + "-\($0)" } : rule.roles
        let origins = input.sources.map(\.id)
        try ProductWire.require(origins.count == count && origins.allSatisfy(ProductWire.identifier))
        for (index, source) in input.sources.enumerated() {
            guard source.role == rule.roles[repeated ? 0 : index] else { throw ProductFailure.denied }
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
        let query = EvidenceQuery.Input(pattern: "request_documents", startId: "request", sourceRevision: "read",
            validAt: now, knownAt: now, coverage: coverage, maxDepth: 2, maxEdges: 128, limit: 64, edges: edges)
        let covered = try EvidenceQuery.covers(query, required: roles)
        let finding: Finding
        if rule.operation == .settlement {
            // Never drop the host's original operation ID on a partial or empty lookup.
            finding = try settlement(input, covered: covered)
        } else if !covered || (rule.operation != .sum && Set(origins).count != count) {
            finding = Finding("incomplete", .missing)
        } else {
            finding = try compare(input, rule: rule, origins: origins)
        }
        return try resolve(finding, rule: rule, request: input, covered: covered, now: now)
    }

    private static func resolve(_ finding: Finding, rule: Rule, request: Request,
                                covered: Bool, now: String) throws -> Result {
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
        let checked = try RunEvaluation.completed(audit, required: required, verified: verified, conflict: conflict)
        let complete = checked && finding.state == .matched
        let prior = pending ? "uncertain" : (delivery && score.accepted > 0 ? "accepted" : "none")
        let gate = try ExecutionCheck.review(.init(operationRef: op, commandRef: request.task, policyRef: "read",
            factsRef: "selected", now: now, allowed: rule.approval == true && finding.state == .proposal,
            cancelled: false, fulfilled: complete, remainingAttempts: 1, prior: prior),
            required: required, verified: verified, conflict: conflict)
        let next = try NextAction.review(.init(snapshotRef: "read", targetRef: request.task,
            coverage: missing ? "partial" : "complete", evidenceRefs: covered ? ["selected"] : [],
            cancelled: false, fulfilled: complete, needsChoice: false,
            hasCandidate: !missing, remainingSteps: 1, remainingMs: 1, capabilities: ["observe", "propose"],
            pendingOperation: pending ? op : nil), required: required, verified: verified, conflicting: conflict)
        guard next.intent != "finish" || complete, gate.decision != "allow" else { throw ProductFailure.denied }
        var outstanding = required.filter { !verified.contains($0) }
        if gate.decision == "reapprove" { outstanding.append("approval") }
        var wake, wakeRequest: String?
        if let due = request.due {
            try ProductWire.require(ProductWire.utc(due))
            if !complete {
                let step = try ResumePolicy.exception(.init(
                    snapshot: .init(state: "waiting", remainingSteps: 1, wakeAt: due, operationRef: pending ? op : nil),
                    event: .init(id: "wake", kind: "wake", consumed: false), now: now),
                    owner: rule.owner, reason: request.task, due: due)
                wake = step.state.wakeAt
                wakeRequest = step.request
            }
        }
        return Result(outcome: finding.outcome, next: next.intent, gate: gate.decision, gateReason: gate.reason,
            audit: score.verdict, complete: complete, owner: complete ? nil : rule.owner, wakeAt: wake,
            wakeRequest: wakeRequest, operation: finding.operation, missing: outstanding)
    }
}
