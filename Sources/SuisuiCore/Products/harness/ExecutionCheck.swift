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

        func prepare(_ original: Input, context: ProductContext) throws -> Input {
            try context.validate()
            try ExecutionCheck.validateInput(original)
            try ProductWire.require([scopeRef, workId, revision, operationRef].allSatisfy(ProductWire.identifier)
                                    && ProductWire.utc(observedAt))
            try ProductWire.bound(attempts.count <= 128)
            try confirmedApproval?.validate()
            guard scopeRef == context.scopeRef, workId == context.workId,
                  operationRef == original.operationRef,
                  confirmedApproval.map({ $0.operationRef == operationRef }) ?? true else {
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
