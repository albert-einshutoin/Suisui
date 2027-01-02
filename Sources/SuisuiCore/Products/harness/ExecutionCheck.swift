import Foundation

enum ExecutionCheck: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        if let approval = input.approval, approval.operationRef != input.operationRef {
            throw ProductFailure.denied
        }
    }

    static func evaluate(_ input: Input) throws -> Output {
        func decision(_ value: String, _ reason: String) -> Output {
            Output(decision: value, reason: reason, operationRef: input.operationRef)
        }
        if input.prior == "accepted" { return decision("deny", "already_accepted") }
        if input.prior == "started" || input.prior == "uncertain" { return decision("reconcile", "result_unknown") }
        if input.cancelled { return decision("deny", "cancelled") }
        if input.fulfilled { return decision("deny", "fulfilled") }
        guard input.allowed else { return decision("deny", "prohibited") }
        guard input.remainingAttempts > 0 else { return decision("deny", "exhausted") }
        guard let approval = input.approval else { return decision("reapprove", "missing_approval") }
        guard approval.commandRef == input.commandRef, approval.policyRef == input.policyRef,
              approval.factsRef == input.factsRef else { return decision("reapprove", "content_changed") }
        guard input.now < approval.expiresAt else { return decision("reapprove", "expired") }
        // v1 cannot prove that approval was issued after the previous attempt was ruled out.
        guard input.prior == "none" else { throw ProductFailure.stale }
        return decision("allow", "approved")
    }

    static func verify(_ output: Output, for input: Input) throws {
        guard output == (try evaluate(input)) else { throw ProductFailure.denied }
    }

    private static func identifiers(_ values: [String]) throws -> Set<String> {
        try ProductWire.require(values.allSatisfy(ProductWire.identifier))
        let unique = Set(values)
        try ProductWire.require(unique.count == values.count)
        return unique
    }

    /// The host binds both sets to one work item and revision before calling.
    /// Business evidence can restrict authority, never supply it or settle a prior attempt.
    static func review(_ input: Input, required: [String], verified: [String], conflict: Bool) throws -> Output {
        try validateInput(input)
        try ProductWire.bound(required.count <= 128 && verified.count <= 128)
        try ProductWire.require(!required.isEmpty)
        let conditions = try identifiers(required)
        let evidence = try identifiers(verified)
        guard evidence.isSubset(of: conditions) else { throw ProductFailure.denied }

        var restricted = input
        restricted.allowed = input.allowed && !conflict && evidence == conditions
        return try evaluate(restricted)
    }

    /// Keep the business decision and the original attempts to reconcile together.
    static func review(_ input: Input, context: ProductContext, ledger: Preflight, effect: EffectKey,
                       history: EffectHistory, required: [String], verified: [String], conflict: Bool)
        throws -> (output: Output, pending: [EffectHistory.Entry]) {
        let checked = try ledger.prepare(input, context: context, effect: effect, history: history)
        let output = try review(checked.input, required: required, verified: verified, conflict: conflict)
        return (output, checked.pending)
    }

    /// Host-normalized identity. A new delivery, approval or policy cannot erase an effect.
    struct EffectKey: Hashable, Sendable {
        let scopeRef, workId, causeRef, effectRef, targetRef, targetRevision: String

        fileprivate func validate() throws {
            try ProductWire.require([scopeRef, workId, causeRef, effectRef, targetRef, targetRevision]
                .allSatisfy(ProductWire.identifier))
        }
    }

    /// Independent search evidence. No workflow or wire reply can supply these fields.
    struct EffectHistory: Sendable {
        struct Entry: Sendable {
            let key: EffectKey
            let operationRef, attemptRef: String
            let state: Preflight.Attempt
        }

        enum Origin: Sendable {
            case ordinary
            /// No surviving records on a known transfer means the outcome is unknown.
            case resuming([Entry])
        }

        let key: EffectKey
        let revision, observedAt, policyRef: String
        let authorized, complete: Bool
        let entries: [Entry]
        var origin: Origin = .ordinary

        fileprivate func matching(operationRef: String) throws -> [Entry] {
            var keys: [String: EffectKey] = [:]
            var positions: [String: [String: Int]] = [:]
            var matches: [Entry] = []

            func collect(_ rows: [Entry], transferring: Bool) throws {
                var seen: [String: Set<String>] = [:]
                for row in rows {
                    try row.key.validate()
                    let op = row.operationRef
                    try ProductWire.require(ProductWire.identifier(op) && ProductWire.identifier(row.attemptRef))
                    guard row.key.scopeRef == key.scopeRef, row.key.workId == key.workId else {
                        throw ProductFailure.denied
                    }
                    if let known = keys[op], known != row.key { throw ProductFailure.denied }
                    keys[op] = row.key
                    try ProductWire.require(seen[op, default: []].insert(row.attemptRef).inserted)
                    if transferring {
                        guard row.key.causeRef == key.causeRef, row.key.effectRef == key.effectRef else {
                            throw ProductFailure.denied
                        }
                    } else if row.key != key && positions[op] == nil {
                        continue
                    }

                    if let index = positions[op]?[row.attemptRef] {
                        // Only a receipt for this exact attempt can settle a lost response.
                        let old = matches[index].state
                        if row.state == .accepted || old == .confirmedAbsent || (old == .running && row.state == .unknown) {
                            matches[index] = row
                        }
                    } else {
                        positions[op, default: [:]][row.attemptRef] = matches.count
                        matches.append(row)
                    }
                }
            }

            if case .resuming(let carried) = origin {
                try ProductWire.bound(carried.count <= 128)
                try collect(carried, transferring: true)
            }
            // A carried operation keeps its original target, even if the proposed target changed.
            if keys[operationRef] == nil { keys[operationRef] = key }
            try collect(entries, transferring: false)
            return matches
        }
    }

    /// Both copies come from the host: frozen at approval and independently resolved
    /// after connector conversion. Never put these bytes on the wire or in an audit log.
    struct Command: Equatable, Sendable {
        let effect: EffectKey
        let principalRef, endpointRef: String
        let arguments: Data

        fileprivate func validate() throws {
            try effect.validate()
            try ProductWire.require(ProductWire.identifier(principalRef) && ProductWire.identifier(endpointRef)
                                    && !arguments.isEmpty)
            try ProductWire.bound(arguments.count <= ProductWire.maxBytes)
        }
    }

    /// One current host grant. No wildcard matching, credential or permission issuance.
    struct Capability: Equatable, Sendable {
        let grantRef, expiresAt: String
        let approval: Approval
        let command: Command

        fileprivate func validate() throws {
            try ProductWire.require(ProductWire.identifier(grantRef) && ProductWire.utc(expiresAt))
            try approval.validate()
            try command.validate()
        }
    }

    /// Host-resolved output identity and mode, frozen separately when the user approves.
    struct WriteIntent: Equatable, Sendable {
        enum Mode: Sendable { case create, overwrite }
        let destinationRef, versionRef: String
        let mode: Mode
        let repair: Bool

        fileprivate func validate() throws {
            try ProductWire.require(ProductWire.identifier(destinationRef) && ProductWire.identifier(versionRef))
        }
    }

    struct WriteGrant: Sendable {
        let capability: Capability
        let approved: WriteIntent
    }

    /// Independently observed host policy for one active workflow stage.
    struct StagePolicy: Sendable {
        let scopeRef, workId, revision, observedAt, policyRef, stageRef, principalRef, endpointRef: String
        let allowed, writes: Bool
    }

    enum StageAction: Sendable {
        case tool(Capability?)
        case write(WriteGrant?, WriteIntent?)
    }

    struct Reservation: Sendable {
        let requestId, revision, attemptRef, expiresAt: String
        let capability: Capability
    }

    enum Checkpoint: Sendable {
        case dryRun
        /// All live claims for this effect, including competing operations.
        case reserved(attemptRef: String, claims: [Reservation], complete: Bool)
    }

    enum Inspection: Equatable, Sendable {
        case stopped(Output)
        case wouldAllow
        case matched
    }

    struct Impact: Sendable {
        let scopeRef, workId, operationRef: String
        let reversible: Bool
        let affectedRefs: [String]

        fileprivate func targets(for ledger: Preflight) throws -> Set<String> {
            try ProductWire.bound(affectedRefs.count <= 128)
            try ProductWire.require(!affectedRefs.isEmpty && [scopeRef, workId, operationRef]
                .allSatisfy(ProductWire.identifier))
            guard scopeRef == ledger.scopeRef, workId == ledger.workId,
                  operationRef == ledger.operationRef else { throw ProductFailure.denied }
            return try identifiers(affectedRefs)
        }
    }

    /// These are host records. Reports of execution or completion cannot settle a ledger entry.
    enum DecisionEvidence: Sendable {
        case read, handled, answered, reviewed, decided, executed, completed, revoked, unavailable
        case executionApproval(record: Approval, approved: Impact, current: Impact)
    }

    /// Host-only evidence for one logical operation across all deliveries.
    /// The host supplies the current ledger view, never a workflow's self-report.
    struct Preflight: Sendable {
        enum Attempt: String, Sendable {
            case running, unknown, accepted, confirmedAbsent
        }

        let scopeRef, workId, revision, operationRef, observedAt: String
        let complete: Bool
        let attempts: [Attempt]
        let confirmedApproval: Approval?

        /// Restrict the independently confirmed grant. Never mint one from a decision or a review.
        func restricting(to evidence: DecisionEvidence) throws -> Self {
            try validateApproval(confirmedApproval)
            var covered = complete
            switch evidence {
            case let .executionApproval(approval, approved, current):
                try validateApproval(approval)
                let before = try approved.targets(for: self)
                let after = try current.targets(for: self)
                if approval == confirmedApproval && approved.reversible == current.reversible && before == after {
                    return self
                }
            case .executed:
                // A reported call can be missing from the ledger after a lost acknowledgement.
                covered = false
            case .read, .handled, .answered, .reviewed, .decided, .completed, .revoked, .unavailable:
                break
            }
            return Self(scopeRef: scopeRef, workId: workId, revision: revision, operationRef: operationRef,
                        observedAt: observedAt, complete: covered, attempts: attempts, confirmedApproval: nil)
        }

        private func validateApproval(_ approval: Approval?) throws {
            guard let approval else { return }
            try approval.validate()
            guard approval.operationRef == operationRef else { throw ProductFailure.denied }
        }

        /// The host owns the stage, policy lookup, reservations and external operation.
        func inspectStep(_ original: Input, context: ProductContext, history: EffectHistory, command: Command,
                         action: StageAction, stage: String, policy: StagePolicy,
                         required: [String], verified: [String], conflict: Bool,
                         at checkpoint: Checkpoint = .dryRun)
            throws -> (outcome: Inspection, pending: [EffectHistory.Entry]) {
            let business = try ExecutionCheck.review(original, context: context, ledger: self, effect: command.effect,
                                                     history: history, required: required, verified: verified,
                                                     conflict: conflict)
            guard business.output.decision == "allow" else { return (.stopped(business.output), business.pending) }
            let result: (outcome: Inspection, pending: [EffectHistory.Entry])
            let writes: Bool
            switch action {
            case .tool(let capability):
                writes = false
                result = try inspect(original, context: context, history: history, command: command,
                                     capability: capability, at: checkpoint)
            case let .write(grant, current):
                writes = true
                result = try inspectWrite(original, context: context, history: history, command: command,
                                          grant: grant, current: current, at: checkpoint)
            }
            if case .stopped = result.outcome { return result }
            try ProductWire.require([stage, policy.scopeRef, policy.workId, policy.revision, policy.policyRef,
                                     policy.stageRef, policy.principalRef, policy.endpointRef]
                .allSatisfy(ProductWire.identifier) && ProductWire.utc(policy.observedAt))
            guard policy.scopeRef == context.scopeRef, policy.workId == context.workId, policy.stageRef == stage,
                  policy.principalRef == command.principalRef, policy.endpointRef == command.endpointRef,
                  policy.writes == writes else {
                throw ProductFailure.denied
            }
            guard policy.revision == context.revision, policy.policyRef == original.policyRef,
                  policy.observedAt == original.now else { throw ProductFailure.stale }
            guard policy.allowed else {
                return (.stopped(Output(decision: "deny", reason: "prohibited", operationRef: original.operationRef)),
                        result.pending)
            }
            return result
        }

        /// Source-only artifact preflight. The host must independently bind the intent at approval.
        func inspectWrite(_ original: Input, context: ProductContext, history: EffectHistory, command: Command,
                          grant: WriteGrant?, current: WriteIntent?, at checkpoint: Checkpoint = .dryRun)
            throws -> (outcome: Inspection, pending: [EffectHistory.Entry]) {
            let result = try inspect(original, context: context, history: history, command: command,
                                     capability: grant?.capability, at: checkpoint)
            if case .stopped = result.outcome { return result }
            guard let grant, let current else { throw ProductFailure.denied }
            try grant.approved.validate()
            try current.validate()
            guard grant.approved == current else { throw ProductFailure.denied }
            return result
        }

        /// Read-only, local final check. A match never consumes the host reservation.
        func inspect(_ original: Input, context: ProductContext, history: EffectHistory,
                     command: Command, capability: Capability?, at checkpoint: Checkpoint = .dryRun)
            throws -> (outcome: Inspection, pending: [EffectHistory.Entry]) {
            try command.validate()
            try capability?.validate()
            let checked = try prepare(original, context: context, effect: command.effect, history: history)
            let result = try ExecutionCheck.evaluate(checked.input)
            // Preserve the v1 priority of accepted and unresolved attempts over cancellation.
            guard result.decision == "allow" else { return (.stopped(result), checked.pending) }
            guard let capability, capability.approval == checked.input.approval,
                  capability.command == command else { throw ProductFailure.denied }
            guard original.now < capability.expiresAt else { throw ProductFailure.stale }

            switch checkpoint {
            case .dryRun:
                return (.wouldAllow, checked.pending)
            case let .reserved(attemptRef, claims, complete):
                try ProductWire.require(ProductWire.identifier(attemptRef))
                try ProductWire.bound(claims.count <= 128)
                guard complete, claims.count <= 1 else { throw ProductFailure.uncertain }
                guard let claim = claims.first else { throw ProductFailure.denied }
                try ProductWire.require([claim.requestId, claim.revision, claim.attemptRef]
                    .allSatisfy(ProductWire.identifier) && ProductWire.utc(claim.expiresAt))
                try claim.capability.validate()
                guard claim.requestId == context.requestId, claim.attemptRef == attemptRef,
                      claim.capability == capability else { throw ProductFailure.denied }
                guard claim.revision == context.revision, original.now < claim.expiresAt else {
                    throw ProductFailure.stale
                }
                return (.matched, checked.pending)
            }
        }

        func prepare(_ original: Input, context: ProductContext, effect: EffectKey,
                     history: EffectHistory) throws -> (input: Input, pending: [EffectHistory.Entry]) {
            guard history.authorized else { throw ProductFailure.denied }
            try ProductWire.bound(history.entries.count <= 128 && attempts.count <= 128)
            try effect.validate()
            try history.key.validate()
            try ProductWire.require(ProductWire.identifier(history.revision) && ProductWire.utc(history.observedAt)
                                    && ProductWire.identifier(history.policyRef))
            guard effect.scopeRef == scopeRef, effect.workId == workId, history.key == effect else {
                throw ProductFailure.denied
            }
            guard history.revision == revision, history.observedAt == observedAt,
                  history.policyRef == original.policyRef else { throw ProductFailure.stale }

            let matches = try history.matching(operationRef: operationRef)
            var covered = complete && history.complete
            if case .resuming(let carried) = history.origin, carried.isEmpty { covered = false }
            // Only the status crosses operations. Never reuse an older operation's grant.
            let combined = Self(scopeRef: scopeRef, workId: workId, revision: revision,
                                operationRef: operationRef, observedAt: observedAt,
                                complete: covered,
                                attempts: attempts + matches.map(\.state), confirmedApproval: confirmedApproval)
            let input = try combined.prepare(original, context: context)
            return (input, matches.filter { $0.state == .running || $0.state == .unknown })
        }

        func prepare(_ original: Input, context: ProductContext) throws -> Input {
            try context.validate()
            try ExecutionCheck.validateInput(original)
            try ProductWire.require([scopeRef, workId, revision, operationRef].allSatisfy(ProductWire.identifier)
                                    && ProductWire.utc(observedAt))
            try ProductWire.bound(attempts.count <= 128)
            try validateApproval(confirmedApproval)
            guard scopeRef == context.scopeRef, workId == context.workId,
                  operationRef == original.operationRef else {
                throw ProductFailure.denied
            }
            guard revision == context.revision, observedAt == original.now else { throw ProductFailure.stale }

            var input = original
            // Never inject a missing grant or substitute a newer one for the submitted grant.
            if input.approval != confirmedApproval { input.approval = nil }
            if input.prior == "accepted" || attempts.contains(.accepted) {
                input.prior = "accepted"
            } else if !complete || input.prior == "uncertain" || attempts.contains(.unknown) {
                input.prior = "uncertain"
            } else if input.prior == "started" || attempts.contains(.running) {
                input.prior = "started"
            } else if attempts.contains(.confirmedAbsent) {
                input.prior = "not_started"
            }
            return input
        }
    }
}
