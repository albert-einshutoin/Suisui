import Foundation

enum NextAction: ProductKernel {
    static func evaluate(_ input: Input) throws -> Output {
        func next(_ intent: String, _ reason: String) -> Output {
            Output(intent: intent, reason: reason, targetRef: input.targetRef, evidenceRefs: input.evidenceRefs)
        }
        if let operation = input.pendingOperation {
            return Output(intent: "reconcile", reason: "unresolved", targetRef: operation, evidenceRefs: input.evidenceRefs)
        }
        if input.cancelled { return next("stop", "cancelled") }
        // The host can confirm receipt while a separate decision is still open.
        if input.fulfilled && !input.needsChoice && !input.evidenceRefs.isEmpty {
            return next("finish", "confirmed")
        }
        if input.remainingSteps == 0 || input.remainingMs == 0 { return next("stop", "exhausted") }
        let candidate: Output
        if input.coverage != "complete" || ((input.fulfilled || input.hasCandidate) && input.evidenceRefs.isEmpty) {
            candidate = next("observe", "incomplete")
        } else if input.needsChoice {
            candidate = next("ask", "ambiguous")
        } else if input.hasCandidate {
            candidate = next("propose", "candidate")
        } else {
            candidate = next("delegate", "extract")
        }
        return input.capabilities.contains(candidate.intent) ? candidate : next("stop", "unavailable")
    }

    static func verify(_ output: Output, for input: Input) throws {
        let expected = try evaluate(input)
        guard output.targetRef == expected.targetRef,
              output.evidenceRefs == expected.evidenceRefs else { throw ProductFailure.denied }
        try ProductWire.require(output.intent == expected.intent && output.reason == expected.reason)
    }

    /// For checks made in this call. Delayed results must use the observation overload.
    static func review(_ input: Input, required: [String], verified: [String],
                       conflicting: Bool) throws -> Output {
        try validateInput(input)
        if input.pendingOperation != nil || input.cancelled { return try evaluate(input) }

        try ProductWire.bound(required.count <= 128 && verified.count <= 128)
        try ProductWire.require(!required.isEmpty && required.allSatisfy(ProductWire.identifier)
            && verified.allSatisfy(ProductWire.identifier))
        let conditions = Set(required)
        let proofs = Set(verified)
        try ProductWire.require(conditions.count == required.count && proofs.count == verified.count
            && Set(input.evidenceRefs).count == input.evidenceRefs.count)
        guard proofs.isSubset(of: conditions) else { throw ProductFailure.denied }

        var claim = input
        // A documented mismatch may explain a failed condition. Present it before asking,
        // without manufacturing a candidate or carrying a decision into a later call.
        let difference = conflicting && input.hasCandidate
        if input.evidenceRefs.isEmpty || (!difference && proofs != conditions) {
            claim.coverage = "unknown"
        }
        claim.fulfilled = input.fulfilled && !conflicting && claim.coverage == "complete"
        if difference { claim.needsChoice = false }
        return try evaluate(claim)
    }

    /// Freeze the checks with the exact read that produced them. Never restamp on handoff.
    struct Observation: Sendable {
        let context: ProductContext
        let targetRef, snapshotRef, formatRef, handoffRef: String
        let observedAt: UInt64
        let evidence: [(ref: String, version: String)]
        let verified: [String]
        let conflicting: Bool
    }

    /// The current host owns the budget, cancellation, approved format and handoff generation.
    static func review(_ input: Input, required: [String], observation: Observation?,
                       plan: Replan, context: ProductContext, formatRef: String?, handoffRef: String,
                       at now: UInt64, resuming prior: Replan? = nil) throws -> Output {
        var claim = try plan.bound(input, context: context, resuming: prior)
        // Recovery uses only current control state, even when the old read is unavailable.
        if claim.pendingOperation != nil || claim.cancelled {
            claim.evidenceRefs = []
            return try evaluate(claim)
        }
        try ProductWire.require(ProductWire.identifier(handoffRef) && (formatRef.map(ProductWire.identifier) ?? true))
        if let read = observation {
            try read.context.validate()
            try ProductWire.require([read.targetRef, read.snapshotRef, read.formatRef, read.handoffRef]
                .allSatisfy(ProductWire.identifier) && read.observedAt <= now)
            guard read.context.scopeRef == context.scopeRef, read.context.workId == context.workId,
                  read.targetRef == claim.targetRef else { throw ProductFailure.denied }
            try ProductWire.bound(read.evidence.count <= 128)
            try ProductWire.require(read.evidence.allSatisfy {
                ProductWire.identifier($0.ref) && ProductWire.identifier($0.version)
            })
            if read.context.requestId == context.requestId, read.context.revision == context.revision,
               read.snapshotRef == claim.snapshotRef, read.formatRef == formatRef, read.handoffRef == handoffRef,
               read.evidence.map(\.ref) == claim.evidenceRefs {
                let checked = try plan.checkEvidence(claim, at: now, observation: read).input
                return try review(checked, required: required, verified: read.verified, conflicting: read.conflicting)
            }
        }
        claim.evidenceRefs = []
        return try review(claim, required: required, verified: [], conflicting: false)
    }

    /// One host-owned plan. Each bit names a node in this generation's topological order.
    /// Affected nodes require revalidation. They carry no authority to act.
    struct ImpactIndex: Sendable {
        private var generation: UInt64 = 0
        private var rows: [UInt32] = []

        static func validate(parents: [UInt32]) throws {
            guard !parents.isEmpty else { throw ProductFailure.invalid }
            guard parents.count <= 32 else { throw ProductFailure.limit }
            var edges = 0
            for (node, mask) in parents.enumerated() {
                // Earlier parents only. This also excludes self-edges and out-of-range bits.
                guard mask >> node == 0 else { throw ProductFailure.invalid }
                edges += mask.nonzeroBitCount
            }
            guard edges <= 64 else { throw ProductFailure.limit }
        }

        mutating func replace(generation next: UInt64, parents: [UInt32]) throws {
            // Invalidate first, even on a rejected update. Never reuse a failed generation.
            rows.removeAll(keepingCapacity: true)
            guard next > generation else { throw ProductFailure.stale }
            generation = next
            try Self.validate(parents: parents)
            rows.append(contentsOf: repeatElement(0, count: parents.count))
            for node in parents.indices.reversed() {
                rows[node] |= 1 << node
                let descendants = rows[node]
                var bits = parents[node]
                while bits != 0 {
                    rows[bits.trailingZeroBitCount] |= descendants
                    bits &= bits - 1
                }
            }
        }

        func affected(generation expected: UInt64, changed: UInt32) throws -> UInt32 {
            guard generation == expected, !rows.isEmpty else { throw ProductFailure.stale }
            let all = UInt32.max >> (32 - rows.count)
            guard changed <= all else { throw ProductFailure.invalid }
            if changed == all { return all }
            var result: UInt32 = 0
            var bits = changed
            while bits != 0 {
                result |= rows[bits.trailingZeroBitCount]
                bits &= bits - 1
            }
            return result
        }
    }
}

extension NextAction {
    /// Host-owned snapshot. No state survives a call and no capability is added.
    struct Replan: Sendable {
        struct Evidence: Sendable {
            let ref: String
            let parents: UInt32
            let recorded: String
            let current: String?
            let validFrom: UInt64
            let expiresAt: UInt64
        }

        let scopeRef, workId, revision, snapshotRef, targetRef: String
        let unresolved: String?
        let requiredRefs: [String]
        let evidence: [Evidence]
        let complete, authorized: Bool
        // An explicit complete adjacency list opts in to the wider bound. Never infer it from overflow.
        var indexedParents: [[Int]]? = nil
        static let indexedLimit = 256

        // History-dependent claims need a sealed snapshot, unlike an individual receipt.
        struct Window: Sendable {
            let snapshotRef: String
            let requiredThrough: UInt64
            let observedThrough: UInt64?
            let expectedCount: Int?
            let positions: [Int]

            func covers(_ snapshot: String, at now: UInt64) throws -> Bool {
                try ProductWire.require(ProductWire.identifier(snapshotRef))
                guard snapshotRef == snapshot else { throw ProductFailure.stale }
                try ProductWire.require(requiredThrough <= now && (observedThrough ?? 0) <= now)
                let bound = expectedCount ?? indexedLimit
                try ProductWire.require(bound >= 0)
                try ProductWire.bound(bound <= indexedLimit && positions.count <= indexedLimit)
                var last = -1
                for position in positions {
                    try ProductWire.require(position > last && position < bound)
                    last = position
                }
                // A prefix, an interior gap or an unknown end cannot certify the whole interval.
                guard let observedThrough, let expectedCount else { return false }
                return observedThrough >= requiredThrough && expectedCount > 0 && positions.count == expectedCount
            }
        }
        var window: Window? = nil

        func prepare(_ original: Input, context: ProductContext, at now: UInt64,
                     resuming prior: Self? = nil) throws -> Input {
            try checked(original, context: context, at: now, resuming: prior).input
        }

        // v1 tests one joint claim. An exploration round can retain individual current proofs.
        private func checked(_ original: Input, context: ProductContext, at now: UInt64,
                             resuming prior: Self?) throws -> (input: Input, usable: [String: Bool]?) {
            let input = try bound(original, context: context, resuming: prior)
            return try checkEvidence(input, at: now)
        }

        fileprivate func bound(_ original: Input, context: ProductContext, resuming prior: Self?) throws -> Input {
            try context.validate()
            try original.validate()
            var input = original
            try ProductWire.require([scopeRef, workId, revision, snapshotRef, targetRef]
                .allSatisfy(ProductWire.identifier))
            guard context.scopeRef == scopeRef, context.workId == workId, input.targetRef == targetRef
            else { throw ProductFailure.denied }
            guard context.revision == revision, input.snapshotRef == snapshotRef else { throw ProductFailure.stale }
            if let prior {
                // The host has not confirmed a receipt. A new snapshot must still name the pinned operation.
                try ProductWire.require([prior.scopeRef, prior.workId, prior.revision, prior.snapshotRef, prior.targetRef]
                    .allSatisfy(ProductWire.identifier) && (prior.unresolved.map(ProductWire.identifier) ?? true))
                guard prior.scopeRef == scopeRef, prior.workId == workId, prior.targetRef == targetRef,
                      let pinned = prior.unresolved, pinned == unresolved else { throw ProductFailure.denied }
            }
            if let unresolved {
                try ProductWire.require(ProductWire.identifier(unresolved))
                if let other = input.pendingOperation, other != unresolved { throw ProductFailure.denied }
                input.pendingOperation = unresolved
            }
            if !authorized { input.capabilities.removeAll() }
            return input
        }

        fileprivate func checkEvidence(_ original: Input, at now: UInt64, observation: Observation? = nil) throws
            -> (input: Input, usable: [String: Bool]?) {
            var input = original
            try ProductWire.bound(requiredRefs.count <= 128)
            try ProductWire.require(requiredRefs.allSatisfy(ProductWire.identifier))
            if let indexedParents {
                try ProductWire.bound(evidence.count <= Self.indexedLimit && indexedParents.count <= Self.indexedLimit)
                try ProductWire.require(indexedParents.count == evidence.count)
            } else if !evidence.isEmpty {
                try ProductWire.bound(evidence.count <= 32)
                try ImpactIndex.validate(parents: evidence.map(\.parents))
            }
            let observedAt = observation?.observedAt ?? now
            var versions = [String: String]()
            for proof in observation?.evidence ?? [] {
                try ProductWire.require(versions.updateValue(proof.version, forKey: proof.ref) == nil)
            }
            // Proofs and their parents must cover both the read and the decision.
            var stale: UInt32 = 0
            var remainingEdges = 512
            // Keep stale IDs too. A later row must not replace a failed proof with the same ID.
            var usable = Dictionary<String, Bool>(minimumCapacity: evidence.count)
            for (node, row) in evidence.enumerated() {
                try ProductWire.require(ProductWire.identifier(row.ref)
                    && ProductWire.identifier(row.recorded) && (row.current.map(ProductWire.identifier) ?? true)
                    && row.validFrom < row.expiresAt)
                var valid = row.current == row.recorded && row.validFrom <= observedAt && now < row.expiresAt
                if observation != nil, let version = versions[row.ref], version != row.recorded { valid = false }
                if let indexedParents {
                    try ProductWire.require(row.parents == 0)
                    let parents = indexedParents[node]
                    try ProductWire.bound(parents.count <= remainingEdges)
                    remainingEdges -= parents.count
                    var last = -1
                    for parent in parents {
                        try ProductWire.require(parent > last && parent < node)
                        last = parent
                        if usable[evidence[parent].ref] != true { valid = false }
                    }
                } else if row.parents & stale != 0 {
                    valid = false
                }
                try ProductWire.require(usable.updateValue(valid, forKey: row.ref) == nil)
                if !valid && indexedParents == nil { stale |= 1 << node }
            }

            let covered = (try window?.covers(snapshotRef, at: now) ?? true)
                && (window?.observedThrough ?? 0) <= observedAt
            if !authorized || !complete || !covered || requiredRefs != input.evidenceRefs ||
                ((input.fulfilled || input.hasCandidate) && requiredRefs.isEmpty) ||
                !requiredRefs.allSatisfy({ usable[$0] == true }) {
                // The flags describe one joint claim. A surviving unrelated ID cannot prove it.
                input.fulfilled = false
                input.hasCandidate = false
                input.coverage = "unknown"
                input.evidenceRefs = []
            }
            return (input, authorized && complete && covered ? usable : nil)
        }
    }
}

// Serial stage amendments are optional and do not change the v1 decision.
extension NextAction.Replan {
    typealias Stage = (ref: String, definition: String)

    enum Assessment: Equatable, Sendable {
        case reconcile(String), reuse, replaceTail, unchanged, replan, hold
    }

    /// The host pins each attempt to one immutable stage definition and its inputs.
    /// Assess one serial prefix. No result grants permission to replace a running worker.
    func assess(_ original: NextAction.Input, context: ProductContext, at now: UInt64,
                resuming prior: Self? = nil, current: [Stage], proposed: [Stage],
                baseRevision: String, observedAttempt: String, running: Bool) throws -> Assessment {
        let input = try prepare(original, context: context, at: now, resuming: prior)
        // A broken proposal cannot hide an operation that was already dispatched.
        if let pending = input.pendingOperation { return .reconcile(pending) }

        try ProductWire.require(ProductWire.identifier(baseRevision) && ProductWire.identifier(observedAttempt))
        for stages in [current, proposed] {
            try ProductWire.bound(stages.count <= 128)
            var seen = Set<String>()
            for stage in stages {
                try ProductWire.require(ProductWire.identifier(stage.ref) && ProductWire.identifier(stage.definition)
                    && seen.insert(stage.ref).inserted)
            }
        }
        guard let index = current.firstIndex(where: { $0.ref == targetRef }) else { throw ProductFailure.invalid }
        let required = Set(requiredRefs)
        try ProductWire.require(required.count == requiredRefs.count)
        guard baseRevision == revision, authorized, !input.cancelled, !input.needsChoice,
              original.fulfilled == !running else { return .hold }
        let prefix = Set(current[...index].map { $0.ref })
        guard input.coverage == "complete", !input.evidenceRefs.isEmpty,
              prefix.isSubset(of: required) else { return .replan }
        // prepare has verified every required row. One attempt cannot prove two stages.
        let proofs = evidence.filter { prefix.contains($0.ref) }
        try ProductWire.require(Set(proofs.map(\.recorded)).count == prefix.count)
        guard proofs.first(where: { $0.ref == targetRef })?.recorded == observedAttempt else { return .hold }
        guard current[...index].elementsEqual(proposed.prefix(index + 1), by: ==) else { return .replan }
        let intent = try NextAction.evaluate(input).intent
        if !running { return intent == "finish" ? .reuse : .hold }
        guard intent == "propose" else { return .hold }
        return current.elementsEqual(proposed, by: ==) ? .unchanged : .replaceTail
    }
}

extension NextAction.Replan {
    struct Finding: Sendable, Equatable {
        enum Outcome: Sendable { case passed, failed }
        let ref, version: String
        let outcome: Outcome
    }

    struct Round: Sendable, Equatable {
        enum Status: Sendable { case more, covered, stalled, limit, blocked }
        fileprivate let scopeRef, workId, targetRef, revision: String
        fileprivate let agenda: [String]
        let number, limit: Int
        let verified: [Finding]
        let remaining: [String]
        let status: Status
    }

    enum Exploration: Sendable, Equatable {
        case reconcile(String), hold, replan, reviewed(Round)
    }

    /// Review a finished observation batch. The host owns the agenda and the verified outcomes.
    /// Only .more suggests another batch. Full coverage can include failed checks.
    func explore(_ original: NextAction.Input, context: ProductContext, at now: UInt64,
                 resuming prior: Self? = nil, after previous: Round? = nil,
                 observations: [Finding], limit: Int) throws -> Exploration {
        let check = try checked(original, context: context, at: now, resuming: prior)
        if let operation = check.input.pendingOperation { return .reconcile(operation) }
        try ProductWire.bound(limit <= 128 && observations.count <= 128)
        let agenda = Set(requiredRefs)
        try ProductWire.require(limit > 0 && !agenda.isEmpty && agenda.count == requiredRefs.count)
        if let previous {
            guard previous.scopeRef == scopeRef, previous.workId == workId, previous.targetRef == targetRef
            else { throw ProductFailure.denied }
            guard previous.revision == revision, previous.agenda == requiredRefs else { return .replan }
            guard previous.status == .more, previous.limit == limit else { return .hold }
        }
        var seen = Set<String>()
        for item in observations {
            try ProductWire.require(ProductWire.identifier(item.ref) && ProductWire.identifier(item.version)
                && seen.insert(item.ref).inserted)
        }
        guard seen.isSubset(of: agenda), observations.map(\.ref) == original.evidenceRefs
        else { throw ProductFailure.denied }
        guard let usable = check.usable, !original.cancelled, !original.needsChoice, !original.fulfilled,
              !original.hasCandidate, original.coverage != "unknown" || observations.isEmpty else { return .hold }

        // Expired parents invalidate both old and new findings. Missing observations never mean failure.
        let versions = Dictionary(uniqueKeysWithValues: evidence.map { ($0.ref, $0.recorded) })
        var retained = [String: Finding]()
        for item in (previous?.verified ?? []) + observations {
            guard usable[item.ref] == true, versions[item.ref] == item.version else { continue }
            if let old = retained[item.ref], old != item { throw ProductFailure.invalid }
            retained[item.ref] = item
        }
        let remaining = requiredRefs.filter { retained[$0] == nil }
        let number = (previous?.number ?? 0) + 1
        let status: Round.Status
        if remaining.isEmpty { status = .covered }
        else if number >= limit { status = .limit }
        else if remaining.count >= (previous?.remaining.count ?? requiredRefs.count) { status = .stalled }
        else if original.remainingSteps == 0 || original.remainingMs == 0 ||
                    !original.capabilities.contains("observe") { status = .blocked }
        else { status = .more }
        return .reviewed(Round(scopeRef: scopeRef, workId: workId, targetRef: targetRef, revision: revision,
            agenda: requiredRefs, number: number, limit: limit, verified: requiredRefs.compactMap { retained[$0] },
            remaining: remaining, status: status))
    }
}

extension NextAction.Replan {
    /// A host-authored, single-entry, single-goal procedure. No operation is executed here.
    struct Procedure: Sendable {
        struct Question: Hashable, Sendable {
            let subject, decision, basis: String
        }

        enum Action: Sendable, Equatable {
            case observe, delegate, ask(Question), propose

            var capability: String {
                switch self {
                case .observe: return "observe"
                case .delegate: return "delegate"
                case .ask: return "ask"
                case .propose: return "propose"
                }
            }
        }

        struct Step: Sendable {
            let ref, version: String
            let action: Action
            let durationMs: Int
            var after: [String] = []
            var cost: Int = 0
            var resource: String?
            var dueAt: UInt64?
        }

        // A fixed decomposition only. Each primitive occurs exactly once.
        enum Task: Sendable {
            case leaf(String), series([Task]), parallel([Task])
        }

        let revision, goal: String
        let steps: [Step]
        fileprivate let parents: [UInt32]
        fileprivate let impact: NextAction.ImpactIndex

        /// Check the host's complete, ordered record of finished steps against this procedure.
        /// This checks completion order only, not authorization, start order or record completeness.
        func acceptsCompletionOrder(_ completed: [String]) throws -> Bool {
            try ProductWire.bound(completed.count <= steps.count)
            try ProductWire.require(completed.allSatisfy(ProductWire.identifier)
                && Set(completed).count == completed.count)
            let positions = Dictionary(uniqueKeysWithValues: steps.enumerated().map { ($0.element.ref, $0.offset) })
            guard completed.allSatisfy({ positions[$0] != nil }) else { throw ProductFailure.denied }
            var seen: UInt32 = 0
            for ref in completed {
                guard let index = positions[ref] else { throw ProductFailure.denied }
                if parents[index] & seen != parents[index] { return false }
                seen |= UInt32(1) << index
            }
            return true
        }

        init(revision: String, entry: String, goal: String, steps: [Step], hierarchy: Task? = nil) throws {
            try ProductWire.require([revision, entry, goal].allSatisfy(ProductWire.identifier) && !steps.isEmpty)
            try ProductWire.bound(steps.count <= 32)
            var edges = [String: Set<String>]()
            var count = 0
            for step in steps {
                try ProductWire.bound(step.after.count <= 64 - count)
                count += step.after.count
                try ProductWire.require(ProductWire.identifier(step.ref) && ProductWire.identifier(step.version)
                    && (step.resource.map(ProductWire.identifier) ?? true)
                    && (1...2147483647).contains(step.durationMs) && (0...2147483647).contains(step.cost)
                    && step.after.allSatisfy(ProductWire.identifier))
                if case .ask(let q) = step.action {
                    try ProductWire.require([q.subject, q.decision, q.basis].allSatisfy(ProductWire.identifier))
                }
                let deps = Set(step.after)
                try ProductWire.require(deps.count == step.after.count && edges[step.ref] == nil)
                edges[step.ref] = deps
            }
            if let hierarchy {
                try ProductWire.require(count == 0)
                var visited = Set<String>()
                // Returning the exits avoids enumerating every path through a join.
                func expand(_ task: Task, from incoming: Set<String>, depth: Int) throws -> Set<String> {
                    try ProductWire.bound(depth <= 32)
                    switch task {
                    case .leaf(let ref):
                        try ProductWire.require(ProductWire.identifier(ref) && edges[ref] != nil
                            && visited.insert(ref).inserted)
                        count += incoming.count
                        try ProductWire.bound(count <= 64)
                        edges[ref] = incoming
                        return [ref]
                    case .series(let parts), .parallel(let parts):
                        try ProductWire.require(parts.count >= 2)
                        try ProductWire.bound(parts.count <= 32)
                        var exits = Set<String>()
                        for part in parts {
                            if case .series = task {
                                exits = try expand(part, from: exits.isEmpty ? incoming : exits, depth: depth + 1)
                            } else {
                                exits.formUnion(try expand(part, from: incoming, depth: depth + 1))
                            }
                        }
                        return exits
                    }
                }
                _ = try expand(hierarchy, from: [], depth: 1)
                try ProductWire.require(visited.count == steps.count)
            }
            // In an acyclic graph a unique source and sink put every node on an entry-to-goal path.
            let refs = Set(edges.keys)
            let used = Set(edges.values.joined())
            try ProductWire.require(used.isSubset(of: refs) && refs.subtracting(used) == [goal]
                && Set(edges.keys.filter { edges[$0]?.isEmpty == true }) == [entry])
            var available = steps.sorted { $0.ref < $1.ref }
            var placed = [String: UInt32]()
            var ordered = [Step]()
            var masks = [UInt32]()
            while !available.isEmpty {
                guard let next = available.firstIndex(where: { step in
                    edges[step.ref]!.allSatisfy { placed[$0] != nil }
                }) else { throw ProductFailure.invalid }
                var step = available.remove(at: next)
                step.after = edges[step.ref]!.sorted()
                masks.append(step.after.reduce(UInt32(0)) { $0 | placed[$1]! })
                placed[step.ref] = 1 << ordered.count
                ordered.append(step)
            }
            var index = NextAction.ImpactIndex()
            try index.replace(generation: 1, parents: masks)
            self.revision = revision
            self.goal = goal
            self.steps = ordered
            parents = masks
            impact = index
        }
    }
}

extension NextAction.Replan {
    struct Limits: Sendable {
        let slots, funds, reserve: Int
        var resources: [String] = []
    }

    struct QuestionKey: Hashable, Sendable {
        let scope, work, goal: String
        let question: Procedure.Question
        let dueAt: UInt64?

        fileprivate func validate() throws {
            try ProductWire.require([scope, work, goal, question.subject, question.decision, question.basis]
                .allSatisfy(ProductWire.identifier))
        }
    }

    struct QuestionGroup: Equatable, Sendable {
        let key: QuestionKey
        var steps: [String]

        fileprivate static func add(_ step: String, for key: QuestionKey, to groups: inout [Self]) {
            if let group = groups.firstIndex(where: { $0.key == key }) {
                groups[group].steps.append(step)
            } else {
                groups.append(.init(key: key, steps: [step]))
            }
        }
    }

    struct Schedule: Equatable, Sendable {
        enum Decision: Equatable, Sendable {
            case reconcile(String), cancelled, finish, waiting, incomplete, stalled
            case budget, resource, deadline, questions([QuestionGroup]), ready([String])
        }

        // Only the validated local planner can construct a comparison result.
        fileprivate let requestId, scopeRef, workId, targetRef, revision, snapshotRef: String
        let decision: Decision
        let reusable, criticalPath: [String]
        let minimumMs, cost: Int
        let waves: [[String]]
        let startsMs: [Int]
        let elapsedMs: Int

        /// Optional model output is only a subset of already eligible IDs in canonical order.
        func shortlist(_ refs: [String], context: ProductContext, target: String,
                       snapshot: String) throws -> [String] {
            try context.validate()
            try ProductWire.bound(refs.count <= 32)
            try ProductWire.require(ProductWire.identifier(target) && ProductWire.identifier(snapshot) && !refs.isEmpty
                && refs.allSatisfy(ProductWire.identifier) && Set(refs).count == refs.count)
            guard context.scopeRef == scopeRef, context.workId == workId, target == targetRef
            else { throw ProductFailure.denied }
            guard context.requestId == requestId, context.revision == revision, snapshot == snapshotRef
            else { throw ProductFailure.stale }
            guard case .ready(let ids) = decision, Set(refs).isSubset(of: ids) else { throw ProductFailure.denied }
            return ids.filter(refs.contains)
        }

        func verify(_ candidate: Self) throws {
            guard candidate == self else { throw ProductFailure.denied }
        }
    }

    /// Pure preview. Bind the procedure and every reused result to the host's current snapshot.
    func schedule(_ original: NextAction.Input, context: ProductContext, at now: UInt64,
                  resuming prior: Self? = nil, procedure: Procedure, limits: Limits,
                  awaiting: [QuestionKey] = [], afterAttempt previous: Schedule? = nil) throws -> Schedule {
        var reusable = [String]()
        var path = [String]()
        var minimum = 0, cost = 0
        func result(_ decision: Schedule.Decision, _ timeline: Procedure.Timeline = .init()) -> Schedule {
            Schedule(requestId: context.requestId, scopeRef: scopeRef, workId: workId, targetRef: targetRef,
                     revision: revision, snapshotRef: snapshotRef, decision: decision, reusable: reusable,
                     criticalPath: path, minimumMs: minimum, cost: cost, waves: timeline.waves,
                     startsMs: timeline.starts, elapsedMs: timeline.elapsed)
        }
        let control = try bound(original, context: context, resuming: prior)
        if let op = control.pendingOperation { return result(.reconcile(op)) }
        if original.cancelled { return result(.cancelled) }
        let check = try checkEvidence(control, at: now)
        guard procedure.goal == targetRef else { throw ProductFailure.denied }
        guard procedure.revision == revision else { throw ProductFailure.stale }
        let steps = procedure.steps
        let refs = Set(steps.map(\.ref))
        let supplied = Set(original.evidenceRefs)
        guard refs == Set(requiredRefs), requiredRefs.count == refs.count,
              supplied.count == original.evidenceRefs.count, supplied.isSubset(of: refs)
        else { throw ProductFailure.denied }
        try ProductWire.bound(limits.slots <= 32 && limits.resources.count <= 32 && awaiting.count <= 32)
        for key in awaiting { try key.validate() }
        try ProductWire.require(limits.slots > 0 && limits.funds >= 0 && limits.reserve >= 0
            && limits.resources.allSatisfy(ProductWire.identifier) && Set(limits.resources).count == limits.resources.count)
        guard original.coverage == "complete", let usable = check.usable else { return result(.incomplete) }
        let recorded = Dictionary(uniqueKeysWithValues: evidence.map { ($0.ref, $0.recorded) })
        var changed: UInt32 = 0
        for (i, step) in steps.enumerated() {
            if !supplied.contains(step.ref) || usable[step.ref] != true || recorded[step.ref] != step.version {
                changed |= 1 << i
            }
        }
        // The immutable index belongs only to this compiled procedure.
        let pending = try procedure.impact.affected(generation: 1, changed: changed)
        let remaining = steps.indices.filter { pending & (1 << $0) != 0 }
        reusable = steps.indices.filter { pending & (1 << $0) == 0 }.map { steps[$0].ref }
        if remaining.isEmpty {
            if original.needsChoice { return result(.waiting) }
            return try result(NextAction.evaluate(check.input).intent == "finish" ? .finish : .incomplete)
        }
        for i in remaining {
            guard original.capabilities.contains(steps[i].action.capability) else { throw ProductFailure.denied }
            if let resource = steps[i].resource, !limits.resources.contains(resource) { return result(.resource) }
            cost += steps[i].cost
        }
        guard remaining.count <= original.remainingSteps, original.remainingMs > 0,
              limits.reserve <= limits.funds, cost <= limits.funds - limits.reserve else { return result(.budget) }

        let parents = procedure.parents
        let frontier = remaining.filter { parents[$0] & pending == 0 }
        var questions = [QuestionGroup]()
        var hasQuestion = false
        for i in frontier {
            guard case .ask(let q) = steps[i].action else { continue }
            hasQuestion = true
            let key = QuestionKey(scope: scopeRef, work: workId, goal: targetRef, question: q, dueAt: steps[i].dueAt)
            if awaiting.contains(key) { continue }
            QuestionGroup.add(steps[i].ref, for: key, to: &questions)
        }
        if hasQuestion && !original.needsChoice { return result(.incomplete) }
        if questions.isEmpty && (original.needsChoice || hasQuestion) { return result(.waiting) }
        if let previous {
            guard previous.scopeRef == scopeRef, previous.workId == workId, previous.targetRef == targetRef,
                  case .ready = previous.decision else { throw ProductFailure.denied }
            guard previous.revision == revision else { throw ProductFailure.stale }
            if !hasQuestion && reusable.count <= previous.reusable.count { return result(.stalled) }
        }

        // Longest dependency chain is a lower bound. Propagate every individual deadline separately.
        var latest = Array(repeating: original.remainingMs, count: steps.count)
        var lengths = Array(repeating: 0, count: steps.count)
        var successor = [Int?](repeating: nil, count: steps.count)
        for i in remaining.reversed() {
            if let due = steps[i].dueAt {
                latest[i] = due <= now ? 0 : Int(min(due - now, UInt64(latest[i])))
            }
            for j in remaining where parents[j] & (1 << i) != 0 {
                latest[i] = min(latest[i], latest[j])
                if lengths[j] > lengths[i] {
                    lengths[i] = lengths[j]
                    successor[i] = j
                }
            }
            lengths[i] += steps[i].durationMs
            latest[i] -= steps[i].durationMs
        }
        var cursor = frontier.max { lengths[$0] < lengths[$1] }
        while let i = cursor {
            path.append(steps[i].ref)
            minimum += steps[i].durationMs
            cursor = successor[i]
        }
        if latest.contains(where: { $0 < 0 }) { return result(.deadline) }

        // A serial candidate can meet a deadline that concurrent dispatch would miss.
        let policies = limits.slots == 1 ? [(false, 1), (true, 1)] : [(false, 1), (true, 1), (true, limits.slots)]
        var best: Procedure.Timeline?
        for (urgent, slots) in policies {
            if let trial = try procedure.timeline(pending, latest: latest, urgent: urgent, slots: slots),
               trial.elapsed < (best?.elapsed ?? Int.max) { best = trial }
        }
        guard let best else { return result(.deadline) }
        if hasQuestion { return result(.questions(questions)) }
        return result(.ready(best.waves[0]), best)
    }
}

extension NextAction.Replan {
    /// A source is an immutable, host-qualified step ID, including its product.
    struct Inquiry: Sendable {
        enum Kind: Equatable, Sendable { case choice(QuestionKey), technical, approval }
        let source: String
        let kind: Kind
    }

    struct DecisionRecord: Equatable, Sendable {
        /// Only a choice the host has attributed to an explicit human answer qualifies.
        enum State: Equatable, Sendable { case explicit(String), proposed, superseded, withdrawn }
        let key: QuestionKey
        let ref, version: String
        let state: State

        fileprivate static func checked(_ records: [Self]) throws -> [Self] {
            try ProductWire.bound(records.count <= 128)
            var byRef = [String: Self]()
            for record in records {
                try record.key.validate()
                try ProductWire.require(ProductWire.identifier(record.ref) && ProductWire.identifier(record.version)
                    && record.ref != record.key.question.subject)
                if case .explicit(let answer) = record.state { try ProductWire.require(ProductWire.identifier(answer)) }
                if let old = byRef.updateValue(record, forKey: record.ref) { try ProductWire.require(old == record) }
            }
            return byRef.values.filter { $0.state != .proposed }.sorted { $0.ref < $1.ref }
        }
    }

    /// A presentation applies to this precise disagreement, not just its topic.
    struct Prompt: Equatable, Sendable {
        let key: QuestionKey
        let conflict: Bool
        let records: [DecisionRecord]
    }

    struct Presentation: Equatable, Sendable {
        enum State: Equatable, Sendable { case waiting, stalled(remindAt: UInt64), reminded }
        let prompt: Prompt
        let state: State
    }

    struct Resolution: Equatable, Sendable {
        enum Advice: Equatable, Sendable {
            case reuse(answer: String, records: [String])
            case ask(Prompt), remind(Prompt), waiting, revalidate
        }
        let group: QuestionGroup
        let advice: Advice
    }

    enum QuestionReview: Equatable, Sendable {
        case reconcile(String), cancelled, blocked, incomplete
        case reviewed([Resolution], technical: [String], approval: [String])
    }

    /// Review a single batch of currently eligible steps. Never consumes a decision,
    /// modifies a plan, grants approval or releases any downstream step.
    func resolveQuestions(_ input: NextAction.Input, context: ProductContext, at now: UInt64,
                          resuming prior: Self? = nil, inquiries: [Inquiry], records: [DecisionRecord],
                          presented: [Presentation] = []) throws -> QuestionReview {
        let control = try bound(input, context: context, resuming: prior)
        if let op = control.pendingOperation { return .reconcile(op) }
        if control.cancelled { return .cancelled }
        try ProductWire.bound(inquiries.count <= 32 && presented.count <= 32)
        var seen = [String: Inquiry.Kind]()
        var groups = [QuestionGroup](), technical = [String](), approval = [String]()
        for item in inquiries {
            try ProductWire.require(ProductWire.identifier(item.source))
            if case .choice(let key) = item.kind {
                try key.validate()
                guard key.scope == scopeRef, key.work == workId, key.goal == targetRef else {
                    throw ProductFailure.denied
                }
            }
            if let other = seen.updateValue(item.kind, forKey: item.source) { try ProductWire.require(other == item.kind) }
        }
        for (source, kind) in seen.sorted(by: { $0.key < $1.key }) {
            switch kind {
            case .technical: technical.append(source)
            case .approval: approval.append(source)
            case .choice(let key): QuestionGroup.add(source, for: key, to: &groups)
            }
        }

        let index = Dictionary(grouping: try DecisionRecord.checked(records), by: \.key)
        var notices = [QuestionKey: Presentation]()
        for notice in presented {
            let key = notice.prompt.key
            try key.validate()
            let history = try DecisionRecord.checked(notice.prompt.records)
            try ProductWire.require(history.allSatisfy { $0.key == key })
            let prompt = Prompt(key: key, conflict: notice.prompt.conflict, records: history)
            let normalized = Presentation(prompt: prompt, state: notice.state)
            if let old = notices.updateValue(normalized, forKey: key) {
                try ProductWire.require(old == normalized)
            }
        }
        guard authorized, control.remainingSteps > 0, control.remainingMs > 0,
              groups.isEmpty || control.capabilities.contains("ask") else { return .blocked }
        let checked = try checkEvidence(control, at: now)
        // The frontier can have valid premises while downstream steps are unfinished.
        // Require the current observation and check each subject and record independently.
        guard control.coverage == "complete", let usable = checked.usable,
              groups.isEmpty || control.needsChoice else { return .incomplete }
        let versions = Dictionary(uniqueKeysWithValues: evidence.map { ($0.ref, $0.recorded) })
        func advice(_ key: QuestionKey) -> Resolution.Advice {
            let q = key.question
            guard key.dueAt.map({ now < $0 }) ?? true, usable[q.subject] == true,
                  versions[q.subject] == q.basis else { return .revalidate }
            let history = index[key] ?? []
            var answers = Set<String>(), sources = [String]()
            for record in history {
                // Never let one unavailable proof silently resolve a conflict.
                guard usable[record.ref] == true, versions[record.ref] == record.version else { return .revalidate }
                guard case .explicit(let answer) = record.state else { continue }
                answers.insert(answer)
                sources.append(record.ref)
            }
            if answers.count == 1, let answer = answers.first { return .reuse(answer: answer, records: sources) }
            let prompt = Prompt(key: key, conflict: answers.count > 1, records: history)
            guard let notice = notices[key], notice.prompt == prompt else { return .ask(prompt) }
            if case .stalled(let due) = notice.state, now >= due { return .remind(prompt) }
            return .waiting
        }
        return .reviewed(groups.map { Resolution(group: $0, advice: advice($0.key)) },
                         technical: technical, approval: approval)
    }
}

extension NextAction.Replan.Procedure {
    fileprivate struct Timeline {
        var waves = [[String]]()
        var starts = [Int]()
        var elapsed = 0
    }

    fileprivate func timeline(_ pending: UInt32, latest: [Int], urgent: Bool, slots: Int) throws -> Timeline? {
        var outstanding = pending
        var running = [Int: Int]()
        var result = Timeline()
        while outstanding != 0 {
            let ready = steps.indices.filter {
                outstanding & (1 << $0) != 0 && running[$0] == nil && parents[$0] & outstanding == 0
            }
            let ordered = ready.sorted { a, b in
                let askA = steps[a].action.capability == "ask"
                let askB = steps[b].action.capability == "ask"
                if askA != askB { return askA }
                if urgent && latest[a] != latest[b] { return latest[a] < latest[b] }
                return steps[a].ref < steps[b].ref
            }
            var wave = [String]()
            var busy = Set(running.keys.compactMap { steps[$0].resource })
            for i in ordered {
                if running.count == slots { break }
                if !running.isEmpty && steps[i].action != .observe {
                    if wave.isEmpty { break }
                    continue
                }
                if let resource = steps[i].resource, !busy.insert(resource).inserted { continue }
                guard result.elapsed <= latest[i] else { return nil }
                running[i] = result.elapsed + steps[i].durationMs
                wave.append(steps[i].ref)
                if steps[i].action != .observe { break }
            }
            if !wave.isEmpty {
                result.waves.append(wave)
                result.starts.append(result.elapsed)
            }
            // Release only the slots and resources that have actually finished at this event.
            guard let next = running.values.min() else { throw ProductFailure.invalid }
            result.elapsed = next
            for (i, finish) in running where finish == next {
                outstanding &= ~(1 << i)
                running.removeValue(forKey: i)
            }
        }
        return result
    }
}
