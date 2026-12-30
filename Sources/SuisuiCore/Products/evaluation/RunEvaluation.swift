import Foundation

enum RunEvaluation: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        // Reject contradictory records before the adapter can receive them.
        _ = try records(input)
    }

    // Only identical deliveries may share an ID within one evidence source.
    private static func index<Row, Value: Equatable>(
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
}
