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
}
