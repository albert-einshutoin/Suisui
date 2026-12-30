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
