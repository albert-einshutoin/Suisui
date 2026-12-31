import Foundation

enum FactValidation: ProductKernel {
    private static func validateRows(_ input: Input) throws {
        try input.validate()
        guard input.facts.allSatisfy({ $0.subject == input.subject }) else { throw ProductFailure.denied }
    }

    static func validateInput(_ input: Input) throws {
        try validateRows(input)
        guard input.facts.count > 1 else { return }
        try ProductWire.require(Set(input.facts.map(\.id)).count == input.facts.count)
    }

    static func evaluate(_ input: Input) throws -> Output {
        try validateInput(input)
        let meeting = input.packRef == "meetings/v1"
        let relation = meeting ? "meeting_document" : "billing_contact"
        let type = meeting ? "document" : "person"
        let facts = input.facts
        let confirmed = facts.filter { $0.certainty == "confirmed" }
        let candidates = Set(facts.map(\.target)).sorted()
        func result(_ status: String, _ reason: String) -> Output {
            Output(status: status, reason: reason,
                   typedFactIds: status == "valid" ? confirmed.map(\.id).sorted() : [],
                   candidates: candidates, evidenceRefs: Set(facts.map(\.evidenceRef)).sorted())
        }
        if facts.contains(where: { $0.relation != relation }) { return result("invalid", "wrong_relation") }
        if facts.contains(where: { $0.targetType != type }) { return result("invalid", "type_mismatch") }
        // Any confirmed target suffices as a comparison point. Inferred alternatives only affect ambiguity.
        if let first = confirmed.first, confirmed.contains(where: { $0.target != first.target }) {
            return result("invalid", "conflict")
        }
        if input.coverage != "complete" { return result("unresolved", "incomplete") }
        if facts.isEmpty { return result("unresolved", "missing") }
        if candidates.count > 1 { return result("unresolved", "ambiguous") }
        if confirmed.isEmpty { return result("unresolved", "unconfirmed") }
        return result("valid", "confirmed")
    }

    static func verify(_ output: Output, for input: Input) throws {
        // Typed callers can bypass ProductPort. Swift compares some non-ASCII IDs equal to ASCII.
        try output.validate()
        let expected = try evaluate(input)
        guard output.candidates == expected.candidates, output.evidenceRefs == expected.evidenceRefs else {
            throw ProductFailure.denied
        }
        try ProductWire.require(output == expected)
    }

    /// Compare every row before selecting confirmed IDs. The output arrays lose the ID-to-source mapping.
    static func confirmedFacts(for input: Input, output: Output, observed: Input) throws -> [Fact] {
        try verify(output, for: input)
        try validateRows(observed)
        let rows = try Dictionary(observed.facts.lazy.map { ($0.id, $0) },
                                  uniquingKeysWith: { _, _ in throw ProductFailure.invalid })
        guard observed.packRef == input.packRef, observed.subject == input.subject else {
            throw ProductFailure.denied
        }
        var missing = false
        for fact in input.facts {
            guard let original = rows[fact.id] else {
                missing = true
                continue
            }
            guard fact == original else { throw ProductFailure.denied }
        }
        guard !missing, rows.count == input.facts.count, observed.coverage == input.coverage else {
            throw ProductFailure.uncertain
        }
        return try output.typedFactIds.map { id in
            guard let fact = rows[id] else { throw ProductFailure.uncertain }
            return fact
        }
    }
}

/// Host-attested, local evidence. Never deserialize this from the candidate or exchange reply.
struct SenseLintReviewCore: Sendable {
    enum Standing: Sendable { case verified, unknown, forbidden, withdrawn }
    typealias Entry = (id: String, subject: String, relation: String, target: String,
                       evidenceRef: String, standing: Standing, objections: [String], cleared: [String])
    let scopeRef, workId, sourceRevision: String
    let complete: Bool
    let entries: [Entry]

    func reviewedFacts(for input: FactValidation.Input, output: FactValidation.Output,
                       observed: FactValidation.Input, context: ProductContext,
                       currentSourceRevision: String) throws -> [FactValidation.Fact] {
        try FactValidation.validateInput(input)
        let ready = try check(input, context: context, currentSourceRevision: currentSourceRevision)
        let facts = try FactValidation.confirmedFacts(for: input, output: output, observed: observed)
        guard ready else { throw ProductFailure.uncertain }
        return facts
    }

    private func checkedEntries(context: ProductContext, currentSourceRevision: String) throws
        -> (rows: [String: Entry], ready: Bool) {
        try context.validate()
        try ProductWire.require([scopeRef, workId, sourceRevision, currentSourceRevision].allSatisfy(ProductWire.identifier))
        try ProductWire.bound(entries.count <= 128)
        guard scopeRef == context.scopeRef, workId == context.workId else { throw ProductFailure.denied }
        // Each entry refers to the independently observed row, including rows not selected for output.
        var byID = [String: Entry]()
        var uncertain = !complete
        var events = 0, resolutions = 0
        for entry in entries {
            try ProductWire.bound(entry.objections.count <= 128 - events && entry.cleared.count <= 128 - resolutions)
            events += entry.objections.count
            resolutions += entry.cleared.count
            try ProductWire.require([entry.id, entry.subject, entry.relation, entry.target, entry.evidenceRef]
                .allSatisfy(ProductWire.identifier))
            try ProductWire.require(byID.updateValue(entry, forKey: entry.id) == nil)
            try ProductWire.require(entry.objections.allSatisfy(ProductWire.identifier)
                && entry.cleared.allSatisfy(ProductWire.identifier))
            let open = Set(entry.objections), cleared = Set(entry.cleared)
            try ProductWire.require(open.count == entry.objections.count && cleared.count == entry.cleared.count)
            guard cleared.isSubset(of: open), entry.standing != .forbidden, entry.standing != .withdrawn else {
                throw ProductFailure.denied
            }
            if open != cleared || entry.standing == .unknown { uncertain = true }
        }
        guard sourceRevision == currentSourceRevision else { throw ProductFailure.stale }
        return (byID, !uncertain)
    }

    private func check(_ input: FactValidation.Input, context: ProductContext,
                       currentSourceRevision: String) throws -> Bool {
        let (byID, ready) = try checkedEntries(context: context, currentSourceRevision: currentSourceRevision)
        var uncertain = !ready
        // A missing observation must not mask a known mismatch in the host review.
        for fact in input.facts {
            guard let entry = byID[fact.id] else { uncertain = true; continue }
            guard entry.subject == fact.subject, entry.relation == fact.relation,
                  entry.target == fact.target, entry.evidenceRef == fact.evidenceRef else {
                throw ProductFailure.denied
            }
        }
        return !uncertain && input.facts.count == entries.count
    }

    typealias Original = (id: String, subject: String, relation: String, target: String,
                          evidenceRef: String, independentlyChecked: Bool)
    typealias Witness = (device: String, round: String, review: Self, originals: [Original])
    static let maxDevices = 16

    /// The host pins membership and the read round independently of incoming device reports.
    static func reconciledFacts(for input: FactValidation.Input, output: FactValidation.Output,
                                observed: FactValidation.Input, context: ProductContext,
                                currentSourceRevision: String, requiredDevices: [String],
                                round: String, witnesses: [Witness]) throws -> [FactValidation.Fact] {
        try context.validate()
        try FactValidation.validateInput(input)
        try ProductWire.bound(requiredDevices.count <= maxDevices && witnesses.count <= maxDevices)
        try ProductWire.require(ProductWire.identifier(round) && ProductWire.identifier(currentSourceRevision)
            && !requiredDevices.isEmpty && requiredDevices.allSatisfy(ProductWire.identifier))
        let roster = Set(requiredDevices)
        try ProductWire.require(roster.count == requiredDevices.count)
        var seen = Set<String>()
        var resolved: [String: Set<String>]?
        var uncertain = false, stale = false
        for witness in witnesses {
            try ProductWire.require(ProductWire.identifier(witness.device) && ProductWire.identifier(witness.round))
            try ProductWire.require(seen.insert(witness.device).inserted)
            guard roster.contains(witness.device) else { throw ProductFailure.denied }
            if witness.round != round { stale = true }
            do {
                if try !witness.review.check(input, context: context, currentSourceRevision: currentSourceRevision) {
                    uncertain = true
                }
            } catch ProductFailure.stale {
                // Keep checking the remaining devices for a known withdrawal or forbidden source.
                stale = true
                continue
            }
            // Two reviews may both be closed yet omit different objections.
            let events = Dictionary(uniqueKeysWithValues: witness.review.entries.map { ($0.id, Set($0.objections)) })
            if let resolved, resolved != events { uncertain = true }
            resolved = events
            // An extractor's confidence or agreement across replicas cannot attest a source row.
            try ProductWire.bound(witness.originals.count <= 128)
            var originals = [String: Original]()
            for row in witness.originals {
                try ProductWire.require([row.id, row.subject, row.relation, row.target, row.evidenceRef]
                    .allSatisfy(ProductWire.identifier))
                try ProductWire.require(originals.updateValue(row, forKey: row.id) == nil)
                if !row.independentlyChecked { uncertain = true }
            }
            for fact in input.facts {
                guard let row = originals[fact.id] else { uncertain = true; continue }
                guard row.subject == fact.subject, row.relation == fact.relation,
                      row.target == fact.target, row.evidenceRef == fact.evidenceRef else {
                    throw ProductFailure.denied
                }
            }
            if originals.count != input.facts.count { uncertain = true }
        }
        if stale { throw ProductFailure.stale }
        let facts = try FactValidation.confirmedFacts(for: input, output: output, observed: observed)
        guard !uncertain, seen == roster else { throw ProductFailure.uncertain }
        return facts
    }

    /// Pinned by the consuming stage before reading the candidate. A nil target asks for a unique lookup.
    struct StageRequirement: Sendable {
        let context: ProductContext
        let packRef, subject: String
        let target: String?
        let rows: [(id: String, evidenceRef: String)]
    }

    static func stageFacts(for input: FactValidation.Input, output: FactValidation.Output,
                           observed: FactValidation.Input, context: ProductContext,
                           currentSourceRevision: String, requiredDevices: [String],
                           round: String, witnesses: [Witness],
                           requirement: StageRequirement) throws -> [FactValidation.Fact] {
        let expected = requirement.context
        try expected.validate()
        try ProductWire.bound(requirement.rows.count <= 128)
        try ProductWire.require(!requirement.rows.isEmpty && ProductWire.identifier(requirement.packRef)
            && ProductWire.identifier(requirement.subject) && (requirement.target.map(ProductWire.identifier) ?? true))
        var required = [String: String]()
        for row in requirement.rows {
            try ProductWire.require(ProductWire.identifier(row.id) && ProductWire.identifier(row.evidenceRef))
            try ProductWire.require(required.updateValue(row.evidenceRef, forKey: row.id) == nil)
        }
        guard expected.scopeRef == context.scopeRef, expected.workId == context.workId,
              expected.requestId == context.requestId, requirement.packRef == input.packRef,
              requirement.subject == input.subject else { throw ProductFailure.denied }
        guard expected.revision == context.revision else { throw ProductFailure.stale }

        // Reconcile every row first. Filtering earlier could hide a conflicting or withdrawn claim.
        let facts = try reconciledFacts(for: input, output: output, observed: observed, context: context,
            currentSourceRevision: currentSourceRevision, requiredDevices: requiredDevices,
            round: round, witnesses: witnesses)
        for row in input.facts {
            if let source = required[row.id], source != row.evidenceRef { throw ProductFailure.denied }
        }
        guard !facts.isEmpty else { return [] }
        if let target = requirement.target, facts.contains(where: { $0.target != target }) {
            throw ProductFailure.denied
        }
        let selected = facts.filter { required[$0.id] != nil }
        guard selected.count == required.count else { throw ProductFailure.uncertain }
        return selected
    }

    enum LearningPurpose { case diagnosis, ruleChange }
    enum Learning: Equatable, Sendable {
        case hypothesis
        case knownIssue(evidenceRefs: [String])
        case ruleChangeRequiresApproval
    }

    /// One host-pinned failure and cause. Evidence IDs denote original sources, never delivery IDs.
    /// This local classification cannot produce a v1 fact, change a rule or grant permission.
    func assessLearning(context: ProductContext, currentSourceRevision: String,
                        failureRef: String, causeRef: String, purpose: LearningPurpose) throws -> Learning {
        try ProductWire.require(ProductWire.identifier(failureRef) && ProductWire.identifier(causeRef))
        let review = try checkedEntries(context: context, currentSourceRevision: currentSourceRevision)
        var observations = Set<String>(), checks = Set<String>()
        for row in review.rows.values {
            guard row.subject == failureRef, row.target == causeRef else { throw ProductFailure.denied }
            switch row.relation {
            case "failure_observation": observations.insert(row.evidenceRef)
            case "independent_check": checks.insert(row.evidenceRef)
            default: throw ProductFailure.denied
            }
        }
        if purpose == .ruleChange { return .ruleChangeRequiresApproval }
        // A copy of any reported source cannot independently corroborate the report.
        guard review.ready, !observations.isEmpty, !checks.isSubset(of: observations) else {
            return .hypothesis
        }
        return .knownIssue(evidenceRefs: observations.union(checks).sorted())
    }
}
