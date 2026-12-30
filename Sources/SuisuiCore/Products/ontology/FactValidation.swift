import Foundation

enum FactValidation: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        guard input.facts.allSatisfy({ $0.subject == input.subject }) else { throw ProductFailure.denied }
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
        let expected = try evaluate(input)
        guard output.candidates == expected.candidates, output.evidenceRefs == expected.evidenceRefs else {
            throw ProductFailure.denied
        }
        try ProductWire.require(output == expected)
    }
}
