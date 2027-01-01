import Foundation

enum RoutePolicy: ProductKernel {
    // This is also the capability gate used by the voice adapter before any calibration exists.
    struct Availability {
        var id: String
        var local, allowsLocalData, requiresNetwork, ready, eligible: Bool
    }

    static func filter(
        _ entries: [Availability], localOnly: Bool, network: Bool
    ) -> (included: [Availability], excluded: [Exclusion]) {
        var included = [Availability]()
        let excluded = screen(entries, localOnly: localOnly, network: network, availability: { $0 }) {
            included.append($0)
            return nil
        }
        included.sort { $0.id < $1.id }
        return (included, excluded)
    }

    private static func screen<Entry>(
        _ entries: [Entry], localOnly: Bool, network: Bool,
        availability: (Entry) -> Availability, consider: (Entry) -> String?
    ) -> [Exclusion] {
        // A repeated ID has no usable index, even when only one copy is ready.
        let indices = Dictionary(entries.indices.map { (availability(entries[$0]).id, Optional($0)) },
                                 uniquingKeysWith: { _, _ in nil })
        var excluded = [Exclusion]()
        // v1 cannot distinguish auxiliary traffic from a transfer of local-only data.
        let canUseNetwork = network && !localOnly
        for (id, index) in indices {
            guard let index else {
                excluded.append(Exclusion(id: id, reason: "duplicate_id"))
                continue
            }
            let entry = entries[index]
            let item = availability(entry)
            if localOnly && !(item.local && item.allowsLocalData) {
                excluded.append(Exclusion(id: id, reason: "data_zone"))
            } else if !canUseNetwork && (!item.local || item.requiresNetwork) {
                excluded.append(Exclusion(id: id, reason: "network"))
            } else if !item.ready {
                excluded.append(Exclusion(id: id, reason: "not_ready"))
            } else if !item.eligible {
                excluded.append(Exclusion(id: id, reason: "capability"))
            } else if let reason = consider(entry) {
                excluded.append(Exclusion(id: id, reason: reason))
            }
        }
        excluded.sort { $0.id < $1.id }
        return excluded
    }

    enum StageBudget: Equatable, Sendable {
        case ready(Input)
        case clarify(Int), noRoute(Int), insufficient(Int) // Zero-based index in requiredLater.
    }

    // Snapshot only. The host holds the funds and replans before each mandatory step.
    // A ready input still needs the ordinary v1 call, including its response checks.
    static func reserving(_ requiredLater: [Input], for current: Input) throws -> StageBudget {
        try ProductWire.bound(requiredLater.count <= 64)
        try validateInput(current)
        guard current.now < current.validUntil else { throw ProductFailure.stale }
        for step in requiredLater {
            try validateInput(step)
            guard step.now == current.now, step.now < step.validUntil else { throw ProductFailure.stale }
        }
        var scoped = current
        for (index, step) in requiredLater.enumerated() {
            let decision = try evaluate(step)
            if decision.decision == "clarify" { return .clarify(index) }
            let excluded = Set(decision.excluded.map(\.id))
            // Lowest expected price need not have the smallest enforceable cap.
            guard decision.decision == "select",
                  let cost = step.candidates.compactMap({ excluded.contains($0.id) ? nil : $0.maxCost }).min()
            else { return .noRoute(index) }
            guard cost <= scoped.remainingCost else { return .insufficient(index) }
            scoped.remainingCost -= cost
        }
        return .ready(scoped)
    }

    // Only for serial work with explicit time slots. The host supplies the live deadline
    // and enforces timeouts. Adding p95 estimates would not give a completion guarantee.
    static func reserving(_ requiredLater: [Input], for current: Input,
                          serialRemainingMs: Int) throws -> StageBudget {
        try ProductWire.require((0...Int(Int32.max)).contains(serialRemainingMs))
        let plan = try reserving(requiredLater, for: current)
        guard case .ready(var scoped) = plan else { return plan }
        let available = requiredLater.reduce(serialRemainingMs) { max(0, $0 - $1.remainingMs) }
        // Zero goes through v1 so even zero-latency candidates are excluded.
        scoped.remainingMs = min(scoped.remainingMs, available)
        return .ready(scoped)
    }

    static func evaluate(_ input: Input) throws -> Output {
        guard input.now < input.validUntil else { throw ProductFailure.stale }
        var winner: Candidate?
        let exclusions = screen(input.candidates, localOnly: input.zone == "local_only",
                                network: input.network, availability: {
            Availability(id: $0.id, local: $0.local, allowsLocalData: $0.allowsLocalData,
                         requiresNetwork: $0.requiresNetwork, ready: $0.ready, eligible: $0.eligible)
        }) { candidate in
            if !candidate.local && !input.allowRemote { return "consent" }
            guard let cost = candidate.maxCost, cost <= input.remainingCost,
                  cost >= candidate.expectedCost else { return "cost" }
            if candidate.p95Ms > input.remainingMs || input.remainingMs == 0 { return "latency" }
            if candidate.qualityBps < input.minimumBps { return "quality" }
            if let best = winner,
               (best.expectedCost, best.p95Ms, best.id) < (candidate.expectedCost, candidate.p95Ms, candidate.id) {
                return nil
            }
            winner = candidate
            return nil
        }
        if input.ambiguous { return Output(decision: "clarify", reason: "ambiguous", excluded: exclusions) }
        guard let best = winner else {
            return Output(decision: "abstain", reason: "no_eligible_route", excluded: exclusions)
        }
        return Output(decision: "select", reason: "qualified", selectedId: best.id,
                      calibrationRef: best.calibrationRef, excluded: exclusions)
    }

    static func verify(_ output: Output, for input: Input) throws {
        // The bounded snapshot determines the winner and every exclusion, even for non-selections.
        let expected = try evaluate(input)
        if output.decision != "select" {
            try ProductWire.require(output.selectedId == nil && output.calibrationRef == nil)
        }
        guard output == expected else { throw ProductFailure.denied }
    }

    // Closed JSON loopback only. A remote adapter must always receive the original IDs.
    // Validate the originals before substituting any strings.
    static func checkedLocalExchange(_ input: Input, context: ProductContext) throws -> Output {
        try context.validate()
        try RoutePolicy.validateInput(input)
        // The only replaced fields are validated ASCII. Even a JSON unicode escape
        // costs at most six bytes per character. Bound the original frame from the
        // actual compact frame, counting both old and new strings conservatively.
        let reserve = input.candidates.reduce(0) {
            $0 + 6 * ($1.id.utf8.count + $1.calibrationRef.utf8.count)
        }
        var slim = input
        // Equal IDs share a rank. Three decimal digits preserve ASCII ordering for all 64.
        let ids = input.candidates.indices.sorted { input.candidates[$0].id < input.candidates[$1].id }
        var rank = ""
        for (i, j) in ids.enumerated() {
            if i == 0 || input.candidates[j].id != input.candidates[ids[i - 1]].id {
                rank = String(100 + i)
            }
            slim.candidates[j].id = rank
            // Calibration references are opaque and appear only on the selected row.
            slim.candidates[j].calibrationRef = String(j)
        }
        func original(_ rank: String) throws -> String {
            guard let n = Int(rank), (100..<(100 + ids.count)).contains(n),
                  slim.candidates[ids[n - 100]].id == rank else { throw ProductFailure.denied }
            return input.candidates[ids[n - 100]].id
        }
        let local = ProductPort<RoutePolicy>(location: .local) {
            try ProductWire.bound($0.count <= ProductWire.maxBytes - reserve)
            return try ProductWire.respond(RoutePolicy.self, to: $0)
        }
        var reply = try local.call(slim, context: context)
        reply.selectedId = try reply.selectedId.map(original)
        if let ref = reply.calibrationRef {
            guard let j = Int(ref), input.candidates.indices.contains(j),
                  input.candidates[j].id == reply.selectedId else { throw ProductFailure.denied }
            reply.calibrationRef = input.candidates[j].calibrationRef
        }
        for i in reply.excluded.indices { reply.excluded[i].id = try original(reply.excluded[i].id) }
        try reply.validate()
        try RoutePolicy.verify(reply, for: input)
        return reply
    }

    struct Tradeoff: Equatable, Sendable {
        let id: String
        let extraCost, extraMs, qualityGainBps: Int
        let dominatedBy: String?
    }

    // On demand only. Quality is a floor in v1, so even the winner may be dominated.
    // Use the exact snapshot passed to the port, including any stage reservations.
    static func tradeoffs(for input: Input, decision: Output) throws -> [Tradeoff] {
        try validateInput(input)
        try decision.validate()
        try verify(decision, for: input)
        guard let id = decision.selectedId else { return [] }
        let excluded = Set(decision.excluded.map(\.id))
        let options = input.candidates.filter { !excluded.contains($0.id) }.sorted { $0.id < $1.id }
        guard let selected = options.first(where: { $0.id == id }) else { throw ProductFailure.denied }
        return options.map { c in
            let better = options.first { other in
                other.expectedCost <= c.expectedCost && other.p95Ms <= c.p95Ms &&
                    other.qualityBps >= c.qualityBps &&
                    (other.expectedCost < c.expectedCost || other.p95Ms < c.p95Ms ||
                        other.qualityBps > c.qualityBps)
            }
            return Tradeoff(id: c.id, extraCost: c.expectedCost - selected.expectedCost,
                            extraMs: c.p95Ms - selected.p95Ms,
                            qualityGainBps: c.qualityBps - selected.qualityBps,
                            dominatedBy: better?.id)
        }
    }

    private static func requireCurrentPolicy(_ input: Input, _ currentPolicyRef: String) throws {
        try ProductWire.require(ProductWire.identifier(input.policyRef) && ProductWire.identifier(currentPolicyRef))
        guard input.policyRef == currentPolicyRef else { throw ProductFailure.stale }
    }

    struct DecisionLimits: Sendable {
        let minimumBps: Int
        let maxCost: Int
    }

    // The host resolves both limits and current external consent independently of read/review state.
    // Re-run the ordinary port on this input even if the previous route still looks applicable.
    static func decisionInput(_ input: Input, currentPolicyRef: String,
                              importance: DecisionLimits, impact: DecisionLimits,
                              explicitRemoteConsent: Bool) throws -> Input {
        try requireCurrentPolicy(input, currentPolicyRef)
        try validateInput(input)
        var scoped = input
        for limit in [importance, impact] {
            try ProductWire.require((0...10_000).contains(limit.minimumBps))
            try ProductWire.require((0...Int(Int32.max)).contains(limit.maxCost))
            scoped.minimumBps = max(scoped.minimumBps, limit.minimumBps)
            scoped.remainingCost = min(scoped.remainingCost, limit.maxCost)
        }
        guard input.now < input.validUntil else { throw ProductFailure.stale }
        scoped.allowRemote = input.allowRemote && explicitRemoteConsent
        return scoped
    }

    // Bind a saved snapshot to the policy independently resolved on the receiving device.
    static func deterministic(_ input: Input, registered: [String], currentPolicyRef: String) throws -> Output {
        try requireCurrentPolicy(input, currentPolicyRef)
        return try deterministic(input, registered: registered)
    }

    // The host supplies only verified deterministic handlers for this task.
    // Keep every row for duplicate detection and ordered exclusion reporting.
    static func deterministic(_ input: Input, registered: [String]) throws -> Output {
        try validateInput(input)
        try ProductWire.bound(registered.count <= 64)
        try ProductWire.require(registered.allSatisfy(ProductWire.identifier))
        let ids = Set(registered)
        try ProductWire.require(ids.count == registered.count)

        var scoped = input
        scoped.zone = "local_only"
        for index in scoped.candidates.indices where !ids.contains(scoped.candidates[index].id) {
            scoped.candidates[index].eligible = false
        }
        return try evaluate(scoped)
    }
}
