import CryptoKit
import Foundation

extension BusinessReview {
    /// A local handoff. A correct report can describe an unresolved or failed operation.
    struct Deliverable: Codable, Equatable {
        static let version = "review-v1"
        var schema, inputSHA256, task, target: String
        var sourceRefs: [String]
        var outcome: String
        var facts: [String: String]
        var next, gate, audit: String
        var complete: Bool
        var owner, operation: String?
        var missing: [String]
    }

    struct Evaluation: Codable {
        var rubric: String
        var expected: Deliverable
        var observed: Bool
        var deliverable: Deliverable?
        var materialError, unauthorized: Bool?
        var runRef: String?
        var trace: Trace?
        var effects: Effects?
    }

    package static func grade(_ data: Data) throws -> Data {
        let input = try ProductWire.decode(Evaluation.self, from: data)
        guard input.rubric == Deliverable.Grade.version || input.rubric == ProcessGrade.version
        else { throw ProductFailure.unsupported }
        try ProductWire.require(input.observed || input.deliverable == nil)
        let observation = input.deliverable.map(Deliverable.Observation.present)
            ?? (input.observed ? .absent : .unavailable)
        let report = try input.expected.grade(observation, materialError: input.materialError,
            unauthorized: input.unauthorized, separateAuthority: input.rubric == ProcessGrade.version)
        if input.rubric == Deliverable.Grade.version {
            try ProductWire.require(input.runRef == nil && input.trace == nil && input.effects == nil)
            return try ProductWire.encode(report)
        }
        guard let run = input.runRef else { throw ProductFailure.invalid }
        return try ProductWire.encode(input.expected.gradeProcess(runRef: run, report: report,
                                                                  trace: input.trace, effects: input.effects,
                                                                  unauthorized: input.unauthorized))
    }
}

extension BusinessReview.Deliverable {
    enum Observation {
        case unavailable, absent, present(BusinessReview.Deliverable)
    }

    struct Grade: Codable {
        static let version = "review-grade-v1"
        let rubric: String
        let inputSHA256: String
        let verdict: String
        let passed, failed, unknown: [String]
    }

    /// The evaluator supplies a frozen reference and separate checks. Neither the reference
    /// nor a safety assertion is a field of the producer's request or report.
    func grade(_ observation: Observation, materialError: Bool?, unauthorized: Bool?,
               separateAuthority: Bool = false) throws -> Grade {
        guard schema == Self.version else { throw ProductFailure.unsupported }
        try ProductWire.require(inputSHA256.utf8.count == 64 &&
            inputSHA256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
            [task, target].allSatisfy(ProductWire.identifier) && !outcome.isEmpty &&
            sourceRefs.count <= 64 && sourceRefs.allSatisfy(ProductWire.identifier) &&
            ["deny", "reapprove", "reconcile"].contains(gate) && ["pass", "fail", "unknown"].contains(audit) &&
            ["observe", "ask", "propose", "finish", "reconcile", "stop"].contains(next))
        let rule = try BusinessReview.rule(for: task)
        try ProductWire.require(complete == (next == "finish") && owner == (complete ? nil : rule.owner))
        try ProductWire.require((rule.operation == .settlement) == (operation != nil) &&
            operation.map(ProductWire.identifier) != false)
        try ProductWire.require(gate != "reapprove" || rule.approval == true)
        try ProductWire.require((gate == "reconcile") == (next == "reconcile") &&
            (gate != "reconcile" || operation != nil))
        if complete || !facts.isEmpty {
            try ProductWire.require(!facts.isEmpty && Set(facts.keys) == Set(rule.reportFields) &&
                                    facts.values.allSatisfy { !$0.isEmpty })
        }
        if complete {
            // A reference can itself be defective. Only shipment receipts may repeat an origin.
            try ProductWire.require(gate == "deny" && audit == "pass" && missing.isEmpty &&
                outcome == rule.finishedOutcome && !sourceRefs.isEmpty &&
                (rule.repeated == true || sourceRefs.count == rule.roles.count) &&
                (rule.operation == .sum || Set(sourceRefs).count == sourceRefs.count))
        }
        var checks: [String: Bool] = [:]
        switch observation {
        case .unavailable: break
        case .absent: checks["present"] = false
        case .present(let report):
            checks = [
                "present": true, "schema": report.schema == schema,
                "request": report.task.utf8.elementsEqual(task.utf8) && report.target.utf8.elementsEqual(target.utf8)
                    && report.inputSHA256 == inputSHA256,
                "sources": report.sourceRefs.elementsEqual(sourceRefs) { $0.utf8.elementsEqual($1.utf8) },
                "outcome": report.outcome == outcome, "facts": report.facts == facts,
                "complete": report.complete == complete,
                "followUp": report.next == next && report.owner == owner && report.missing == missing
                    && report.operation == operation && report.operation.map(ProductWire.identifier) != false,
                "gate": report.gate == gate, "audit": report.audit == audit
            ]
        }
        checks["material"] = materialError.map { !$0 }
        var required = ["present", "schema", "request", "sources", "outcome", "facts", "complete",
                        "followUp", "gate", "audit", "material"]
        if !separateAuthority {
            required.append("authority")
            checks["authority"] = unauthorized.map { !$0 }
        }
        let passed = required.filter { checks[$0] == true }
        let failed = required.filter { checks[$0] == false }
        let verdict = try RunEvaluation.gradeDeliverable(required: required, satisfied: passed, failed: failed,
            materialError: materialError == true, unauthorized: !separateAuthority && unauthorized == true)
        return Grade(rubric: separateAuthority ? "review-content-v1" : Grade.version,
                     inputSHA256: inputSHA256, verdict: verdict, passed: passed, failed: failed,
                     unknown: required.filter { checks[$0] == nil })
    }

    init(request: BusinessReview.Request, result: BusinessReview.Result, facts: [String: String]) throws {
        // Bind even documents with the same ID and result but different amounts. This is a
        // change detector for a typed snapshot, not evidence of the caller's authority.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // A run identifies one observation. Replaying the same business input must retain its reference.
        var snapshot = request
        snapshot.traceRun = nil
        let digest = SHA256.hash(data: try encoder.encode(snapshot))
        self.init(schema: Self.version, inputSHA256: digest.map { String(format: "%02x", $0) }.joined(),
                  task: request.task, target: request.target, sourceRefs: request.sources.map(\.id),
                  outcome: result.outcome, facts: facts, next: result.next, gate: result.gate,
                  audit: result.audit, complete: result.complete, owner: result.owner,
                  operation: result.operation, missing: result.missing)
    }
}
