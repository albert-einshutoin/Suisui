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

            try ProductWire.bound(requiredRefs.count <= 128)
            try ProductWire.require(requiredRefs.allSatisfy(ProductWire.identifier))
            if let indexedParents {
                try ProductWire.bound(evidence.count <= Self.indexedLimit && indexedParents.count <= Self.indexedLimit)
                try ProductWire.require(indexedParents.count == evidence.count)
            } else if !evidence.isEmpty {
                try ProductWire.bound(evidence.count <= 32)
                try ImpactIndex.validate(parents: evidence.map(\.parents))
            }
            // Scan once in topological order. Expiration can move the frontier with no version change.
            var stale: UInt32 = 0
            var remainingEdges = 512
            // Keep stale IDs too. A later row must not replace a failed proof with the same ID.
            var usable = Dictionary<String, Bool>(minimumCapacity: evidence.count)
            for (node, row) in evidence.enumerated() {
                try ProductWire.require(ProductWire.identifier(row.ref)
                    && ProductWire.identifier(row.recorded) && (row.current.map(ProductWire.identifier) ?? true)
                    && row.validFrom < row.expiresAt)
                var valid = row.current == row.recorded && row.validFrom <= now && now < row.expiresAt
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

            if !authorized { input.capabilities.removeAll() }
            let covered = try window?.covers(snapshotRef, at: now) ?? true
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
