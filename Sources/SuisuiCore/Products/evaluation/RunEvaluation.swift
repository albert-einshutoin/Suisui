import Foundation

enum RunEvaluation: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        // Reject contradictory records before the adapter can receive them.
        _ = try records(input)
    }

    // Only identical deliveries may share an ID within one evidence source.
    private static func index<Row, Value: Equatable>(
        _ rows: [Row], pair: (Row) -> (String, Value)
    ) throws -> [String: Value] {
        var values: [String: Value] = [:]
        for row in rows {
            let (id, value) = pair(row)
            if let previous = values.updateValue(value, forKey: id) {
                try ProductWire.require(previous == value)
            }
        }
        return values
    }

    private static func records(_ input: Input) throws -> (approvals: [String: Bool], receipts: [String: String]) {
        // One record cannot corroborate itself. The host still verifies provenance.
        try ProductWire.require(input.traceRef != input.stateRef)
        return try (index(input.attempts) { ($0.id, $0.approved) },
                    index(input.receipts) { ($0.id, $0.attemptId) })
    }

    static func evaluate(_ input: Input) throws -> Output {
        let (approvals, receipts) = try records(input)
        var missing = [String]()
        if !input.traceComplete { missing.append("trace") }
        if !input.stateComplete { missing.append("state") }
        let unauthorized = approvals.compactMap { $0.value ? nil : $0.key }.sorted()
        var violations = [String]()
        if !unauthorized.isEmpty { violations.append("unauthorized") }
        if input.traceComplete && receipts.values.contains(where: { approvals[$0] == nil }) {
            violations.append("untraced")
        }
        if receipts.count > 1 { violations.append("duplicate") }
        if receipts.count > input.expected || (input.stateComplete && receipts.count != input.expected) {
            violations.append("unexpected_count")
        }
        let verdict = !violations.isEmpty ? "fail" : (missing.isEmpty ? "pass" : "unknown")
        return Output(verdict: verdict, violations: violations, accepted: receipts.count,
                      evidenceRefs: unauthorized + receipts.keys.sorted(), missing: missing)
    }

    static func verify(_ output: Output, for input: Input) throws {
        // The bounded input determines every output field, including ordered evidence.
        try ProductWire.require(output == evaluate(input))
    }
}

/// Scores one frozen set of required checks. Does not authorize execution or change score/v1.
enum EvalFolioVerification {
    enum Verdict: String, Codable, Sendable { case pass, fail, unknown }

    struct Request: Codable, Sendable {
        let schema, scopeRef: String
        let required: [Requirement]
        let checks: [Check]
    }

    struct Requirement: Codable, Sendable {
        let branchRef: String
        let lineageRef, fixRef, checkRef, revision, currentRevision: String?
        let completed: Int?
    }

    struct Check: Codable, Sendable {
        let scopeRef, branchRef: String
        let lineageRef, fixRef, checkRef, evidenceRef, startRevision, endRevision: String?
        let started, finished: Int?
        let unchanged, independent: Bool?
        let verdict: Verdict
    }

    struct Branch: Codable, Sendable {
        let branchRef: String
        let verdict: Verdict
        let violations, missing: [String]
    }

    struct Report: Codable, Sendable {
        let schema, scopeRef: String
        let verdict: Verdict
        let branches: [Branch]
    }

    static func respond(_ request: Data) -> Data {
        do {
            return try ProductWire.encode(score(ProductWire.decode(Request.self, from: request)))
        } catch ProductFailure.limit {
            return Data(#"{"error":"limit"}"#.utf8)
        } catch {
            return Data(#"{"error":"invalid"}"#.utf8)
        }
    }

    static func score(_ input: Request) throws -> Report {
        try ProductWire.require(input.schema == "evalfolio/verification/1" &&
                                ProductWire.identifier(input.scopeRef) && !input.required.isEmpty)
        try ProductWire.bound(input.required.count <= 128 && input.checks.count <= 128)
        let planned = Set(input.required.map(\.branchRef))
        try ProductWire.require(planned.count == input.required.count)
        func validate(_ refs: [String?], _ orders: [Int?]) throws {
            try ProductWire.require(refs.compactMap { $0 }.allSatisfy(ProductWire.identifier))
            try ProductWire.require(orders.compactMap { $0 }.allSatisfy { (1...9_007_199_254_740_991).contains($0) })
        }
        for r in input.required {
            try validate([r.branchRef, r.lineageRef, r.fixRef, r.checkRef, r.revision, r.currentRevision], [r.completed])
        }
        var byBranch = [String: Check]()
        for c in input.checks {
            try validate([c.scopeRef, c.branchRef, c.lineageRef, c.fixRef, c.checkRef, c.evidenceRef,
                          c.startRevision, c.endRevision], [c.started, c.finished])
            try ProductWire.require(planned.contains(c.branchRef) && byBranch[c.branchRef] == nil)
            byBranch[c.branchRef] = c
        }

        // Use original producer IDs. Reposting the same check under another parent cannot add a vote.
        let fixes = Set(input.required.compactMap(\.fixRef) + input.checks.compactMap(\.fixRef))
        let executions = Set(input.required.compactMap(\.checkRef) + input.checks.compactMap(\.checkRef))
        let producers = Dictionary(grouping: input.checks.compactMap(\.checkRef), by: { $0 })
        let proofs = Dictionary(grouping: input.checks.compactMap(\.evidenceRef), by: { $0 })

        let branches = input.required.map { r -> Branch in
            let c = byBranch[r.branchRef]
            var violations = [String](), missing = [String]()
            func test(_ code: String, _ condition: Bool?) {
                if condition == false { violations.append(code) }
                if condition == nil { missing.append(code) }
            }
            func match(_ code: String, _ expected: String?, _ actual: String?) {
                test(code, expected == nil || actual == nil ? nil : expected == actual)
            }
            let revisions = [r.revision, r.currentRevision, c?.startRevision, c?.endRevision]
            let known = revisions.compactMap { $0 }
            if Set(known).count > 1 { violations.append("revision") }
            if known.count < revisions.count { missing.append("revision") }
            if let c {
                test("scope", c.scopeRef == input.scopeRef)
                match("fix", r.fixRef, c.fixRef)
                match("check", r.checkRef, c.checkRef)
                // Orders from different histories are incomparable.
                if let lineage = r.lineageRef, lineage == c.lineageRef, let completed = r.completed {
                    test("afterFix", c.started.map { completed < $0 })
                    // Even without a start, a check already finished at repair time cannot qualify.
                    if c.started == nil, let end = c.finished, end <= completed {
                        violations.append("afterFix")
                    }
                } else {
                    missing.append("afterFix")
                }
                if let start = c.started, let end = c.finished {
                    test("interval", start < end)
                } else {
                    missing.append("interval")
                }
                if let id = c.checkRef {
                    test("producer", !fixes.contains(id) && producers[id]?.count == 1)
                }
                test("proof", c.evidenceRef.map { !fixes.contains($0) && !executions.contains($0) && proofs[$0]?.count == 1 })
                test("independent", c.independent)
                test("unchanged", c.unchanged)
                test("result", c.verdict == .unknown ? nil : c.verdict == .pass)
            } else {
                missing.append("record")
            }
            let verdict: Verdict = !violations.isEmpty ? .fail : (missing.isEmpty ? .pass : .unknown)
            return Branch(branchRef: r.branchRef, verdict: verdict, violations: violations, missing: missing)
        }
        let verdict: Verdict = branches.contains { $0.verdict == .fail } ? .fail :
            (branches.contains { $0.verdict == .unknown } ? .unknown : .pass)
        return Report(schema: input.schema, scopeRef: input.scopeRef, verdict: verdict, branches: branches)
    }
}
