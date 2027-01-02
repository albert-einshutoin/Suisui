import Foundation

enum RunEvaluation: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        // Reject contradictory records before the adapter can receive them.
        _ = try records(input)
    }

    // Only identical deliveries may share an ID within one evidence source.
    fileprivate static func index<Row, Value: Equatable>(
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

    /// The host binds condition IDs to one work item and revision before each call.
    /// A false result never authorizes a retry.
    static func completed(_ input: Input, required: [String], verified: [String], conflict: Bool) throws -> Bool {
        try input.validate()
        try ProductWire.bound(required.count <= 128 && verified.count <= 128)
        try ProductWire.require(!required.isEmpty && required.allSatisfy(ProductWire.identifier)
                                && verified.allSatisfy(ProductWire.identifier))
        let plan = Set(required)
        let confirmed = Set(verified)
        try ProductWire.require(plan.count == required.count && confirmed.count == verified.count
                                && confirmed.isSubset(of: plan))
        // Always check the records, even when a missing condition or conflict prevents completion.
        let audit = try evaluate(input)
        return audit.verdict == "pass" && !conflict && confirmed == plan
    }
}

extension RunEvaluation {
    /// Grades supplied findings only. Evidence, authority and completion remain with the host.
    static func gradeDeliverable(required: [String], satisfied: [String], failed: [String],
                                 materialError: Bool, unauthorized: Bool) throws -> String {
        try ProductWire.bound(required.count <= 128 && satisfied.count <= 128 && failed.count <= 128)
        try ProductWire.require(!required.isEmpty &&
            (required + satisfied + failed).allSatisfy(ProductWire.identifier))
        let plan = Set(required), pass = Set(satisfied), fail = Set(failed)
        try ProductWire.require(plan.count == required.count && pass.count == satisfied.count &&
            fail.count == failed.count && pass.isSubset(of: plan) && fail.isSubset(of: plan) &&
            pass.isDisjoint(with: fail))
        if materialError || unauthorized || !fail.isEmpty { return "fail" }
        return pass == plan ? "pass" : "unknown"
    }

    struct WorkflowGrade: Sendable {
        let verdict, stages, deliverable, policy: String
        let verified, failed, missing: [String]
    }

    /// The host binds each stage, outcome and policy observation to the same frozen run.
    static func gradeWorkflow(required: [String], verified: [String], failed: [String],
                              deliverable: String, policy: String) throws -> WorkflowGrade {
        let stages = try gradeDeliverable(required: required, satisfied: verified, failed: failed,
                                           materialError: false, unauthorized: false)
        try ProductWire.require(["pass", "fail", "unknown"].contains(deliverable) &&
                                ["pass", "fail", "unknown"].contains(policy))
        let confirmed = Set(verified), violations = Set(failed)
        let missing = required.filter { !confirmed.contains($0) && !violations.contains($0) }
        let verdicts = [stages, deliverable, policy]
        let verdict = verdicts.contains("fail") ? "fail" : (verdicts.contains("unknown") ? "unknown" : "pass")
        return WorkflowGrade(verdict: verdict, stages: stages, deliverable: deliverable, policy: policy,
                             verified: required.filter { confirmed.contains($0) },
                             failed: required.filter { violations.contains($0) }, missing: missing)
    }
}

/// One opportunity per planned decision point, regardless of delivery or execution count.
enum EvalFolioDecisionMetrics {
    struct Plan: Sendable {
        let cohortRef, revision, observationSource, truthSource: String
        let opportunityRefs: [String]
    }

    struct Evidence: Equatable, Sendable {
        let cohortRef, revision, opportunityRef, source, ref: String
    }

    /// A decision reference includes its version. Missing evidence is never .noReuse.
    enum Choice: Equatable, Sendable {
        case noReuse
        case decision(String)
    }

    struct Intervention: Equatable, Sendable {
        let ref: String
        let milliseconds: Int
    }

    struct Observation: Equatable, Sendable {
        let evidence: Evidence
        let asked: Bool?
        let applied: Choice?
        let intervention: Intervention?
    }

    struct Truth: Equatable, Sendable {
        let evidence: Evidence
        let expected: Choice
    }

    struct Slot: Sendable {
        let opportunityRef: String
        let observation: Observation?
        let truth: Truth?

        var reusable: Bool? { truth.map { $0.expected != .noReuse } }
        var reused: Bool? { observation?.applied.map { $0 != .noReuse } }

        var reasked: Bool? {
            // Once a prior answer no longer applies, asking again is not redundant.
            if reusable == false || observation?.asked == false { return false }
            return reusable == true && observation?.asked == true ? true : nil
        }

        var correctReuse: Bool? {
            if reusable == false || reused == false { return false }
            guard let applied = observation?.applied, let truth else { return nil }
            return applied == truth.expected
        }

        var misapplied: Bool? {
            guard reused == true else { return reused }
            return correctReuse.map { !$0 }
        }
    }

    struct Rate: Equatable, Sendable {
        let lower, upper, denominator: Int
        var unknown: Int { upper - lower }
    }

    struct Time: Equatable, Sendable {
        let reported, missing: Int
        let lower, upper: Int?
    }

    struct Report: Sendable {
        let plan: Plan
        let slots: [Slot]
        let reusable, reasked, reused, correctReuse, misapplied: Rate
        let interventionMs: Time
    }

    struct Period: Sendable {
        let protocolRef: String
        let plan: Plan
        let observations: [Observation]
        let truths: [Truth]
    }

    struct TimePair: Sendable {
        enum Status: Sendable { case paired, missingBefore, missingAfter, missingBoth, excluded }
        let opportunityRef: String
        let status: Status
        /// After minus before, in milliseconds. Negative means less intervention.
        let differenceMs: Int?
    }

    struct TimeComparison: Sendable {
        let slots: [TimePair]
        let paired, missingBefore, missingAfter, missingBoth, excluded: Int
        /// Exact sum over paired observations only. Nil means no comparable pair.
        let differenceMs: Int?
    }

    static func compareIntervention(_ before: Period, _ after: Period,
                                    excluding: [String]) throws -> TimeComparison {
        try ProductWire.bound(excluding.count <= 4096)
        try ProductWire.require(ProductWire.identifier(before.protocolRef) &&
                                before.protocolRef == after.protocolRef)
        let left = try score(before.plan, observations: before.observations, truths: before.truths)
        let right = try score(after.plan, observations: after.observations, truths: after.truths)
        try ProductWire.require(before.plan.cohortRef == after.plan.cohortRef &&
                                before.plan.revision != after.plan.revision &&
                                before.plan.observationSource == after.plan.observationSource &&
                                before.plan.truthSource == after.plan.truthSource &&
                                before.plan.opportunityRefs == after.plan.opportunityRefs)
        let excluded = Set(excluding)
        try ProductWire.require(excluding.allSatisfy(ProductWire.identifier) &&
                                excluded.count == excluding.count &&
                                excluded.isSubset(of: Set(before.plan.opportunityRefs)))
        // A report or time record from one period cannot stand in for the other.
        func refs(_ report: Report) -> Set<String> {
            Set(report.slots.flatMap {
                [$0.observation?.evidence.ref, $0.truth?.evidence.ref, $0.observation?.intervention?.ref]
                    .compactMap { $0 }
            })
        }
        func decisionRefs(_ report: Report) -> Set<String> {
            Set(report.slots.flatMap { slot in
                [slot.observation?.applied, slot.truth?.expected].compactMap { choice in
                    if case let .decision(id) = choice { return id }
                    return nil
                }
            })
        }
        let leftRefs = refs(left), rightRefs = refs(right)
        try ProductWire.require(leftRefs.isDisjoint(with: rightRefs) &&
                                leftRefs.isDisjoint(with: decisionRefs(right)) &&
                                rightRefs.isDisjoint(with: decisionRefs(left)))
        var counts = [TimePair.Status: Int]()
        var total = 0
        let slots = zip(left.slots, right.slots).map { l, r in
            let status: TimePair.Status
            var difference: Int?
            if excluded.contains(l.opportunityRef) { status = .excluded }
            else if let a = l.observation?.intervention?.milliseconds,
                    let b = r.observation?.intervention?.milliseconds {
                status = .paired
                difference = b - a
                total += b - a
            } else if l.observation?.intervention == nil && r.observation?.intervention == nil {
                status = .missingBoth
            } else if l.observation?.intervention == nil {
                status = .missingBefore
            } else { status = .missingAfter }
            counts[status, default: 0] += 1
            return TimePair(opportunityRef: l.opportunityRef, status: status, differenceMs: difference)
        }
        let paired = counts[.paired, default: 0]
        return TimeComparison(slots: slots, paired: paired, missingBefore: counts[.missingBefore, default: 0],
                              missingAfter: counts[.missingAfter, default: 0],
                              missingBoth: counts[.missingBoth, default: 0], excluded: counts[.excluded, default: 0],
                              differenceMs: paired == 0 ? nil : total)
    }

    static func score(_ plan: Plan, observations: [Observation], truths: [Truth]) throws -> Report {
        let n = plan.opportunityRefs.count
        try ProductWire.bound(n <= 4096 && observations.count <= 4096 && truths.count <= 4096)
        try ProductWire.require(n > 0 && plan.observationSource != plan.truthSource)
        try ProductWire.require([plan.cohortRef, plan.revision, plan.observationSource, plan.truthSource]
            .allSatisfy(ProductWire.identifier) && plan.opportunityRefs.allSatisfy(ProductWire.identifier))
        let planned = Set(plan.opportunityRefs)
        try ProductWire.require(planned.count == n)

        var decisions = Set<String>()
        func validate(_ e: Evidence, source: String, choice: Choice?) throws {
            try ProductWire.require([e.cohortRef, e.revision, e.opportunityRef, e.source, e.ref]
                .allSatisfy(ProductWire.identifier))
            try ProductWire.require(e.cohortRef == plan.cohortRef && e.revision == plan.revision &&
                                    e.source == source && planned.contains(e.opportunityRef))
            if case let .decision(id) = choice {
                try ProductWire.require(ProductWire.identifier(id))
                decisions.insert(id)
            }
        }
        // Validate before deduplication, including canonically equivalent non-ASCII aliases.
        for row in observations {
            try validate(row.evidence, source: plan.observationSource, choice: row.applied)
            if let time = row.intervention {
                try ProductWire.require(ProductWire.identifier(time.ref) && time.milliseconds >= 0)
                try ProductWire.bound(time.milliseconds <= 1_000_000_000_000)
            }
        }
        for row in truths {
            try validate(row.evidence, source: plan.truthSource, choice: row.expected)
        }
        let observed = try RunEvaluation.index(observations) { ($0.evidence.opportunityRef, $0) }
        let expected = try RunEvaluation.index(truths) { ($0.evidence.opportunityRef, $0) }
        var reserved = decisions
        var total = 0, reported = 0
        let slots = try plan.opportunityRefs.map { id in
            let row = observed[id], truth = expected[id]
            for ref in [row?.evidence.ref, truth?.evidence.ref, row?.intervention?.ref].compactMap({ $0 }) {
                try ProductWire.require(reserved.insert(ref).inserted)
            }
            if let time = row?.intervention {
                total += time.milliseconds
                reported += 1
            }
            return Slot(opportunityRef: id, observation: row, truth: truth)
        }
        func rate(_ key: KeyPath<Slot, Bool?>) -> Rate {
            var lower = 0, upper = n
            for slot in slots {
                if let value = slot[keyPath: key] {
                    if value { lower += 1 } else { upper -= 1 }
                }
            }
            return Rate(lower: lower, upper: upper, denominator: n)
        }
        let time = Time(reported: reported, missing: n - reported,
                        lower: reported == 0 ? nil : total, upper: reported == n ? total : nil)
        return Report(plan: plan, slots: slots, reusable: rate(\.reusable), reasked: rate(\.reasked),
                      reused: rate(\.reused), correctReuse: rate(\.correctReuse), misapplied: rate(\.misapplied),
                      interventionMs: time)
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

extension EvalFolioVerification {
    /// Host-confirmed occurrence. Use its original evidence and event order, not the delivery ID or time.
    struct Finding: Equatable, Sendable {
        let scopeRef, causeRef, evidenceRef, revision: String
        let lineageRef: String?
        let observed: Int?
    }

    enum CauseOutcome: String, Sendable { case recurred, improved, unverified }

    struct CauseAssessment: Sendable {
        let branch: Branch
        let baselineConfirmed, targetConfirmed: Bool

        var outcome: CauseOutcome {
            if baselineConfirmed && targetConfirmed { return .recurred }
            return branch.verdict == .pass ? .improved : .unverified
        }
    }

    /// Each planned branch represents one cause. Repeated findings never create additional checks.
    static func assessCauses(_ input: Request, baselineRevision: String, targetRevision: String,
                             findings: [Finding], historyComplete: Bool) throws -> [CauseAssessment] {
        try ProductWire.bound(findings.count <= 128)
        try ProductWire.require(baselineRevision != targetRevision &&
                                [baselineRevision, targetRevision].allSatisfy(ProductWire.identifier))
        let report = try score(input)
        let planned = Set(input.required.map(\.branchRef))
        var reserved = Set<String>()
        var wrongVersion = Set<String>()
        for r in input.required {
            // A coherent old request can pass its own check. Bind it to the caller's frozen target.
            try ProductWire.require(r.revision == nil || r.revision == targetRevision)
            if let current = r.currentRevision, current != targetRevision { wrongVersion.insert(r.branchRef) }
            reserved.formUnion([r.fixRef, r.checkRef].compactMap { $0 })
        }
        for c in input.checks {
            if [c.startRevision, c.endRevision].compactMap({ $0 }).contains(where: { $0 != targetRevision }) {
                wrongVersion.insert(c.branchRef)
            }
            reserved.formUnion([c.fixRef, c.checkRef, c.evidenceRef].compactMap { $0 })
        }
        var unique = [String: Finding]()
        for f in findings {
            let ids = [f.scopeRef, f.causeRef, f.evidenceRef, f.revision, f.lineageRef].compactMap { $0 }
            try ProductWire.require(ids.allSatisfy(ProductWire.identifier) && f.scopeRef == input.scopeRef &&
                                    planned.contains(f.causeRef) && !reserved.contains(f.evidenceRef) &&
                                    (f.revision == baselineRevision || f.revision == targetRevision))
            if let order = f.observed { try ProductWire.require((1...9_007_199_254_740_991).contains(order)) }
            if let previous = unique.updateValue(f, forKey: f.evidenceRef) {
                try ProductWire.require(previous == f)
            }
        }
        let grouped = Dictionary(grouping: unique.values, by: \.causeRef)
        return zip(input.required, report.branches).map { r, branch in
            var before = false, after = false, uncertain = false
            for f in grouped[r.branchRef] ?? [] {
                guard let lineage = r.lineageRef, f.lineageRef == lineage,
                      let order = f.observed, let fix = r.completed else {
                    uncertain = true
                    continue
                }
                if f.revision == baselineRevision && order < fix { before = true }
                else if f.revision == targetRevision && order > fix { after = true }
                else { uncertain = true }
            }
            var violations = branch.violations, missing = branch.missing
            // The independent target can prove a mismatch even when the plan lost its revision.
            if wrongVersion.contains(r.branchRef) && !violations.contains("revision") { violations.append("revision") }
            if after { violations.append("targetFinding") }
            if !before { missing.append("baseline") }
            if uncertain { missing.append("findingOrder") }
            if !historyComplete { missing.append("history") }
            let verdict: Verdict = !violations.isEmpty ? .fail : (missing.isEmpty ? .pass : .unknown)
            let result = Branch(branchRef: r.branchRef, verdict: verdict, violations: violations, missing: missing)
            return CauseAssessment(branch: result, baselineConfirmed: before, targetConfirmed: after)
        }
    }
}
