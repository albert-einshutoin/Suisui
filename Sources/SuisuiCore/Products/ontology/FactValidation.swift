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

    /// A host record, not a search hit or a v1 fact. Redeliveries retain their original ID.
    struct DecisionRecord: Equatable, Sendable {
        enum State: Equatable, Sendable {
            case explicit(value: String, premises: [String: String], validFrom: String, validUntil: String)
            case undecided, pendingReview, superseded
            case inferred, read, handled, approval, executed, completed
        }
        let id, subject, questionRef, evidenceRef: String
        let state: State
    }

    enum DecisionAssessment: Equatable, Sendable {
        case reusable(value: String, evidenceRefs: [String])
        case unresolved
        case invalidated(ids: [String])
        case conflict
    }

    /// One question on one subject. The independent review contains only explicit decisions.
    /// A reusable answer carries no execution authority.
    func assessDecision(context: ProductContext, currentSourceRevision: String, subject: String,
                        questionRef: String, currentPremises: [String: String], at time: String,
                        records: [DecisionRecord]) throws -> DecisionAssessment {
        func validate(_ premises: [String: String]) throws {
            try ProductWire.require(premises.allSatisfy {
                ProductWire.identifier($0.key) && ProductWire.identifier($0.value)
            })
        }
        try ProductWire.bound(records.count <= 128 && currentPremises.count <= 128)
        try ProductWire.require(ProductWire.identifier(subject) && ProductWire.identifier(questionRef)
            && ProductWire.utc(time))
        try validate(currentPremises)
        let review = try checkedEntries(context: context, currentSourceRevision: currentSourceRevision)
        var seen = [String: DecisionRecord](), answers = Set<String>(), evidence = Set<String>()
        var invalidated = [String](), matched = 0, remaining = 128
        var pending = !review.ready
        for record in records {
            try ProductWire.require([record.id, record.subject, record.questionRef, record.evidenceRef]
                .allSatisfy(ProductWire.identifier))
            guard record.subject == subject, record.questionRef == questionRef else { throw ProductFailure.denied }
            if case let .explicit(value, premises, start, end) = record.state {
                try ProductWire.bound(premises.count <= remaining)
                remaining -= premises.count
                try validate(premises)
                try ProductWire.require(ProductWire.identifier(value) && ProductWire.utc(start)
                    && ProductWire.utc(end) && start < end)
            }
            if let previous = seen.updateValue(record, forKey: record.id) {
                guard previous == record else { throw ProductFailure.denied }
                continue
            }
            switch record.state {
            case .undecided, .pendingReview: pending = true
            case .superseded: invalidated.append(record.id)
            case .inferred, .read, .handled, .approval, .executed, .completed: continue
            case let .explicit(value, premises, start, end):
                guard let row = review.rows[record.id] else { pending = true; continue }
                guard row.subject == subject, row.relation == questionRef, row.target == value,
                      row.evidenceRef == record.evidenceRef else { throw ProductFailure.denied }
                matched += 1
                guard row.standing == .verified else { continue }
                guard !premises.isEmpty, !currentPremises.isEmpty else { pending = true; continue }
                guard start <= time, time < end, premises == currentPremises else {
                    invalidated.append(record.id)
                    continue
                }
                answers.insert(value)
                evidence.insert(row.evidenceRef)
            }
        }
        // Neither arrival order nor an expired correction may revive an older answer.
        if answers.count > 1 { return .conflict }
        if !invalidated.isEmpty { return .invalidated(ids: invalidated.sorted()) }
        guard !pending, matched == review.rows.count, let value = answers.first else { return .unresolved }
        return .reusable(value: value, evidenceRefs: evidence.sorted())
    }
}

// Local host records only. The vocabulary, provenance and observation times are not model output.
extension SenseLintReviewCore {
    /// The host pins the requested target before observation. Each pair identifies one verified
    /// row and its original source, never a delivery ID or an unreviewed extraction.
    static func sameTarget(expected: String, observed: [String], origins: [String], minimum: Int) throws -> Bool {
        try ProductWire.bound(observed.count <= 128 && origins.count <= 128)
        try ProductWire.require(observed.count == origins.count && (1...128).contains(minimum))
        // Validate every ID before an early mismatch or a Set can hide malformed input.
        try ProductWire.require(ProductWire.identifier(expected) && observed.allSatisfy(ProductWire.identifier)
            && origins.allSatisfy(ProductWire.identifier))
        return observed.allSatisfy { $0 == expected } && Set(origins).count >= minimum
    }

    /// One target field per document. The host identifies the field in a specific form version.
    struct TargetDocument: Hashable, Sendable {
        let source, role, field, revision, value: String

        fileprivate func validate() throws {
            try ProductWire.require([source, role, field, revision, value].allSatisfy(ProductWire.identifier))
        }
    }

    /// Independent host record for this exact spelling and revision, never inferred from the reading.
    struct TargetOriginal: Sendable {
        let document: TargetDocument
        let origin, authority, target: String
    }

    static func sameTarget(expected: String, observed: [TargetDocument], originals: [TargetOriginal],
                           requiredRoles: [String], minimum: Int) throws -> Bool {
        try ProductWire.bound(observed.count <= 128 && originals.count <= 128 && requiredRoles.count <= 128)
        try ProductWire.require(!requiredRoles.isEmpty && requiredRoles.allSatisfy(ProductWire.identifier)
            && Set(requiredRoles).count == requiredRoles.count)
        for document in observed { try document.validate() }
        var sources = Set<String>()
        for original in originals {
            try original.document.validate()
            try ProductWire.require(ProductWire.identifier(original.authority)
                && sources.insert(original.document.source).inserted)
        }
        guard try sameTarget(expected: expected, observed: originals.map(\.target),
                             origins: originals.map(\.origin), minimum: minimum) else { return false }

        // Redelivery is harmless only if the whole reading agrees. Never pick a winner by order.
        let documents = originals.map(\.document)
        guard Set(observed) == Set(documents), Set(documents.map(\.role)) == Set(requiredRoles),
              Set(originals.map(\.authority)).count >= minimum else { return false }
        var roots = [String: TargetOriginal]()
        for original in originals {
            if let prior = roots.updateValue(original, forKey: original.origin) {
                guard prior.authority == original.authority, prior.document.role == original.document.role,
                      prior.document.revision == original.document.revision else { return false }
            }
        }
        return true
    }

    struct Vocabulary: Codable, Sendable {
        struct Rule: Codable, Equatable, Sendable {
            let relation, targetType: String
            let minCount, maxCount, minOrigins: Int
        }

        let namespace, revision, subjectType: String
        let rules: [Rule]

        fileprivate func index() throws -> [String: Rule] {
            try ProductWire.bound(rules.count <= 128)
            try ProductWire.require(!rules.isEmpty && [namespace, revision, subjectType].allSatisfy(ProductWire.identifier))
            var result = [String: Rule]()
            for rule in rules {
                try ProductWire.require(ProductWire.identifier(rule.relation) && ProductWire.identifier(rule.targetType))
                try ProductWire.require(rule.minCount >= 0 && (1...128).contains(rule.maxCount)
                    && rule.minCount <= rule.maxCount && (1...128).contains(rule.minOrigins))
                try ProductWire.require(result.updateValue(rule, forKey: rule.relation) == nil)
            }
            // One row can support only one target of one relation.
            try ProductWire.require(rules.reduce(0) { $0 + $1.minCount * $1.minOrigins } <= 128)
            return result
        }

        struct Difference: Codable, Equatable, Sendable {
            let added, removed, changed: [String]
            let subjectTypeChanged, backwardCompatible: Bool
        }

        /// Structural inclusion of the old constraints, never permission to rebind old observations.
        func changes(from previous: Self) throws -> Difference {
            let old = try previous.index(), new = try index()
            guard namespace == previous.namespace else { throw ProductFailure.denied }
            let subjectChanged = subjectType != previous.subjectType
            try ProductWire.require(revision != previous.revision || (!subjectChanged && old == new))
            let added = new.keys.filter { old[$0] == nil }.sorted()
            let removed = old.keys.filter { new[$0] == nil }.sorted()
            let changed = old.keys.filter { new[$0] != nil && new[$0] != old[$0] }.sorted()
            let compatible = !subjectChanged && removed.isEmpty
                && added.allSatisfy { new[$0]?.minCount == 0 }
                && changed.allSatisfy { key in
                    guard let before = old[key], let after = new[key] else { return false }
                    return before.targetType == after.targetType && after.minCount <= before.minCount
                        && after.maxCount >= before.maxCount && after.minOrigins <= before.minOrigins
                }
            return Difference(added: added, removed: removed, changed: changed,
                              subjectTypeChanged: subjectChanged, backwardCompatible: compatible)
        }
    }

    struct Snapshot: Codable, Sendable {
        struct Row: Codable, Sendable {
            enum Basis: String, Codable, Sendable { case checkedOriginal, ai, extraction }
            let fact: FactValidation.Fact
            let basis: Basis
            let observedAt, validFrom, validUntil: String
        }
        struct Source: Codable, Sendable {
            enum Kind: String, Codable, Sendable { case original, copy, ai }
            let id: String
            let kind: Kind
            let parent, withdrawnAt: String?
        }
        let context: ProductContext
        let namespace, vocabularyRevision, sourceRevision, subject, subjectType: String
        let rows: [Row]
        let sources: [Source]

        /// Validate even unused sources. Do not let filtering a withdrawn edge hide an invalid chain.
        fileprivate func provenance(at time: String) throws
            -> (sources: [String: Source], withdrawn: Set<String>, missingParent: Bool) {
            try ProductWire.bound(sources.count <= 128)
            var byID = [String: Source]()
            for source in sources {
                try ProductWire.require(ProductWire.identifier(source.id)
                    && byID.updateValue(source, forKey: source.id) == nil)
                try ProductWire.require((source.kind == .copy) == (source.parent != nil))
                if let parent = source.parent { try ProductWire.require(ProductWire.identifier(parent)) }
                if let date = source.withdrawnAt { try ProductWire.require(ProductWire.utc(date)) }
            }
            var withdrawn = Set<String>(), missingParent = false
            for source in sources.sorted(by: { $0.id < $1.id }) {
                var current = source, seen = Set<String>()
                while true {
                    try ProductWire.require(seen.insert(current.id).inserted)
                    if let date = current.withdrawnAt, date <= time { withdrawn.insert(source.id) }
                    guard let parent = current.parent else { break }
                    try ProductWire.bound(seen.count <= 8)
                    guard let next = byID[parent] else { missingParent = true; break }
                    current = next
                }
            }
            return (byID, withdrawn, missingParent)
        }
    }

    struct Assessment: Codable, Equatable, Sendable {
        struct Issue: Codable, Equatable, Sendable {
            let relation: String?
            let reason: String
        }
        let status: String
        let issues: [Issue]
        let typedFactIds, hypothesisIds, withdrawnFactIds, inactiveFactIds: [String]
    }

    func assess(_ snapshot: Snapshot, vocabulary: Vocabulary, context: ProductContext,
                subject: String, currentSourceRevision: String, at time: String) throws -> Assessment {
        let rules = try vocabulary.index()
        try ProductWire.bound(snapshot.rows.count <= 128)
        try snapshot.context.validate()
        try ProductWire.require(ProductWire.utc(time) && [subject, snapshot.subject, snapshot.subjectType,
            snapshot.namespace, snapshot.vocabularyRevision, snapshot.sourceRevision].allSatisfy(ProductWire.identifier))
        let review = try checkedEntries(context: context, currentSourceRevision: currentSourceRevision)
        guard snapshot.context.scopeRef == context.scopeRef, snapshot.context.workId == context.workId,
              snapshot.context.requestId == context.requestId, snapshot.subject == subject,
              snapshot.namespace == vocabulary.namespace else { throw ProductFailure.denied }
        guard snapshot.context.revision == context.revision, snapshot.sourceRevision == currentSourceRevision,
              snapshot.vocabularyRevision == vocabulary.revision else { throw ProductFailure.stale }

        let provenance = try snapshot.provenance(at: time)
        var seen = Set<String>(), missing = false
        var invalid = [Assessment.Issue](), pending = [Assessment.Issue]()
        var active = [String: [Snapshot.Row]]()
        var confirmed = [String](), hypotheses = [String](), affected = [String](), inactive = [String]()
        if snapshot.subjectType != vocabulary.subjectType {
            invalid.append(.init(relation: nil, reason: "subject_type_mismatch"))
        }
        var unknownRelations = Set<String>(), mistyped = Set<String>(), revoked = Set<String>()
        for row in snapshot.rows {
            let fact = row.fact
            try fact.validate()
            try ProductWire.require(seen.insert(fact.id).inserted)
            try ProductWire.require([row.observedAt, row.validFrom, row.validUntil].allSatisfy(ProductWire.utc)
                && row.validFrom < row.validUntil)
            guard fact.subject == subject else { throw ProductFailure.denied }
            if let entry = review.rows[fact.id] {
                guard entry.subject == subject, entry.relation == fact.relation, entry.target == fact.target,
                      entry.evidenceRef == fact.evidenceRef else { throw ProductFailure.denied }
            } else { missing = true }
            if let rule = rules[fact.relation] {
                if rule.targetType != fact.targetType { mistyped.insert(fact.relation) }
            } else { unknownRelations.insert(fact.relation) }
            if provenance.sources[fact.evidenceRef] == nil { missing = true }
            if row.observedAt > time { throw ProductFailure.stale }
            let removed = provenance.withdrawn.contains(fact.evidenceRef)
            if removed { affected.append(fact.id) }
            guard row.validFrom <= time, time < row.validUntil else { inactive.append(fact.id); continue }
            if removed { revoked.insert(fact.relation); continue }
            active[fact.relation, default: []].append(row)
        }
        for name in unknownRelations.sorted() { invalid.append(.init(relation: name, reason: "wrong_relation")) }
        for name in mistyped.sorted() { invalid.append(.init(relation: name, reason: "type_mismatch")) }
        for name in revoked.sorted() { invalid.append(.init(relation: name, reason: "withdrawn")) }
        if !complete { pending.append(.init(relation: nil, reason: "incomplete")) }
        if provenance.missingParent { pending.append(.init(relation: nil, reason: "missing_parent")) }
        if missing || seen.count != review.rows.count { pending.append(.init(relation: nil, reason: "missing_evidence")) }
        if entries.contains(where: { $0.standing == .unknown }) { pending.append(.init(relation: nil, reason: "unknown_authority")) }
        if entries.contains(where: { $0.objections.count != $0.cleared.count }) {
            pending.append(.init(relation: nil, reason: "open_objection"))
        }

        for rule in vocabulary.rules.sorted(by: { $0.relation < $1.relation }) {
            let rows = active[rule.relation] ?? []
            var support = [String: Set<String>]()
            for row in rows {
                let fact = row.fact
                // A model may cite a real source. Check the row basis independently of the source kind.
                if row.basis == .checkedOriginal, fact.certainty == "confirmed",
                   provenance.sources[fact.evidenceRef]?.kind == .original,
                   review.rows[fact.id]?.standing == .verified {
                    support[fact.target, default: []].insert(fact.evidenceRef)
                    confirmed.append(fact.id)
                } else { hypotheses.append(fact.id) }
            }
            if support.count > rule.maxCount {
                invalid.append(.init(relation: rule.relation, reason: "conflict"))
            } else if Set(rows.map(\.fact.target)).count > support.count {
                pending.append(.init(relation: rule.relation, reason: "unconfirmed_target"))
            } else if support.count < rule.minCount {
                pending.append(.init(relation: rule.relation, reason: "missing_required"))
            } else if support.values.contains(where: { $0.count < rule.minOrigins }) {
                pending.append(.init(relation: rule.relation, reason: "insufficient_origins"))
            }
        }
        let status = !invalid.isEmpty ? "invalid" : pending.isEmpty && review.ready ? "valid" : "unresolved"
        return Assessment(status: status, issues: invalid + pending,
            typedFactIds: status == "valid" ? confirmed.sorted() : [], hypothesisIds: hypotheses.sorted(),
            withdrawnFactIds: affected.sorted(), inactiveFactIds: inactive.sorted())
    }
}
