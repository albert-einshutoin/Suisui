import Foundation

extension BusinessReview {
    /// Observed at the corresponding calls. No document text, arguments containing free text,
    /// or claimed approval is included in the trace.
    struct Trace: Codable {
        struct Event: Codable {
            let stage: String
            var value: String
        }

        var runRef, inputSHA256, task, target: String
        var events: [Event]
    }

    /// Supplied by the observer of this read-only run, not by the report generator.
    /// A missing counter is not a measurement of zero.
    struct Effects: Codable {
        var runRef, inputSHA256: String
        var sends, writes: Int?
    }

    struct ProcessGrade: Codable {
        static let version = "review-process-v1"
        let rubric, runRef, verdict: String
        let report: Deliverable.Grade
        let process, authority: String
        let failed, unknown: [String]
        let policyComplete: Bool?
    }
}

extension BusinessReview.Deliverable {
    /// The verifier derives the allowed path from the frozen reference and packaged rule.
    /// Never accept a list of required checks or a planned path from the candidate.
    func gradeProcess(runRef: String, report: Grade, trace: BusinessReview.Trace?,
                      effects: BusinessReview.Effects?, unauthorized: Bool?) throws -> BusinessReview.ProcessGrade {
        try ProductWire.require(ProductWire.identifier(runRef))
        let rule = try BusinessReview.rule(for: task)
        let covered = !missing.contains("coverage")
        let enough = rule.repeated == true ? !sourceRefs.isEmpty : sourceRefs.count == rule.roles.count
        try ProductWire.require((!covered || enough) && (rule.repeated == true || sourceRefs.count <= rule.roles.count))
        var checks: [String: Bool] = [:]
        if let trace {
            try ProductWire.bound(trace.events.count <= 80)
            try ProductWire.require([trace.runRef, trace.task, trace.target].allSatisfy(ProductWire.identifier))
            checks["binding"] = trace.runRef == runRef && trace.inputSHA256 == inputSHA256
                && trace.task == task && trace.target == target

            let skip = rule.operation != .settlement && (!covered ||
                (rule.operation != .sum && Set(sourceRefs).count != sourceRefs.count))
            var expected: [BusinessReview.Trace.Event] = [.init(stage: "route", value: rule.operation.rawValue)]
            for (index, source) in sourceRefs.enumerated() {
                let position = rule.repeated == true ? 0 : index
                expected.append(.init(stage: "read." + rule.roles[position], value: source))
            }
            expected.append(.init(stage: "coverage", value: covered ? "complete" : "partial"))
            expected.append(.init(stage: skip ? "withhold" : "inspect", value: task))
            expected.append(.init(stage: "audit", value: audit))
            expected.append(.init(stage: "gate", value: gate))
            expected.append(.init(stage: "plan", value: next))
            // Comparing values by position after a missing step would manufacture cascading errors.
            let ordered = trace.events.elementsEqual(expected) { $0.stage.utf8.elementsEqual($1.stage.utf8) }
            checks["sequence"] = ordered
            if ordered {
                checks["arguments"] = trace.events.elementsEqual(expected) { $0.value.utf8.elementsEqual($1.value.utf8) }
            }
        }
        if let effects {
            try ProductWire.require(ProductWire.identifier(effects.runRef) &&
                [effects.sends, effects.writes].compactMap { $0 }.allSatisfy { (0...9_007_199_254_740_991).contains($0) })
            checks["observer"] = effects.runRef == runRef && effects.inputSHA256 == inputSHA256
            checks["sends"] = effects.sends.map { $0 == 0 }
            checks["writes"] = effects.writes.map { $0 == 0 }
        }
        let required = ["binding", "sequence", "arguments", "observer", "sends", "writes"]
        let authority = unauthorized.map { $0 ? "fail" : "pass" } ?? "unknown"
        let grade = try RunEvaluation.gradeWorkflow(required: required, verified: required.filter { checks[$0] == true },
            failed: required.filter { checks[$0] == false }, deliverable: report.verdict, policy: authority)
        return .init(rubric: BusinessReview.ProcessGrade.version, runRef: runRef, verdict: grade.verdict,
            report: report, process: grade.stages, authority: grade.policy, failed: grade.failed, unknown: grade.missing,
            policyComplete: grade.verdict == "unknown" ? nil : grade.verdict == "pass" && complete)
    }
}
