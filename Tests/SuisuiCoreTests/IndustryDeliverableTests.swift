import XCTest
@testable import SuisuiCore

final class IndustryDeliverableTests: XCTestCase {
    typealias Report = BusinessReview.Deliverable

    private struct Reference: Decodable {
        let inputSHA256: String
        let facts: [String: String]
        let missing: [String]
        let owner, operation: String?
    }

    private func fixtures() throws -> [(id: String, request: BusinessReview.Request, expected: Report)] {
        func data(_ name: String) throws -> Data {
            try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json")))
        }
        let cases = try JSONDecoder().decode([BusinessReviewTests.Case].self, from: data("industry-reviews"))
        let references = try JSONDecoder().decode([String: Reference].self, from: data("industry-deliverables"))
        XCTAssertEqual(cases.count, 30)
        XCTAssertEqual(Set(references.keys), Set(cases.map(\.id)))
        XCTAssertEqual(Set(references.values.map(\.inputSHA256)).count, 30)
        return try cases.map { row in
            let ref = try XCTUnwrap(references[row.id])
            var request = row.input
            request.deliverableVersion = "review-v1"
            let expected = Report(schema: "review-v1", inputSHA256: ref.inputSHA256,
                task: request.task, target: request.target, sourceRefs: request.sources.map(\.id),
                outcome: row.expect, facts: ref.facts, next: row.next, gate: row.gate, audit: row.audit,
                complete: row.complete, owner: ref.owner, operation: ref.operation, missing: ref.missing)
            return (row.id, request, expected)
        }
    }

    func testProcessObservationIsOptInAndKeepsTheExistingReference() throws {
        let row = try XCTUnwrap(fixtures().first)
        let original = try ProductWire.encode(row.request)
        var input = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        func review(_ data: Data) throws -> [String: Any] {
            let output = try BusinessReview.review(data)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: output) as? [String: Any])
        }
        let normal = try review(original)
        XCTAssertNil(normal["trace"])
        input["traceRun"] = "attempt-1"
        var traced = try review(JSONSerialization.data(withJSONObject: input))
        let trace = try XCTUnwrap(traced.removeValue(forKey: "trace") as? [String: Any])
        XCTAssertEqual(trace["runRef"] as? String, "attempt-1")
        XCTAssertEqual(trace["inputSHA256"] as? String, row.expected.inputSHA256)
        XCTAssertEqual(traced as NSDictionary, normal as NSDictionary)
        input["traceRun"] = ""
        XCTAssertThrowsError(try review(JSONSerialization.data(withJSONObject: input)))
        input["traceRun"] = "attempt-1"
        input["deliverableVersion"] = nil
        XCTAssertThrowsError(try review(JSONSerialization.data(withJSONObject: input)))
    }

    typealias Trace = BusinessReview.Trace
    typealias Effects = BusinessReview.Effects
    typealias Evaluation = BusinessReview.Evaluation

    private func grade(_ evaluation: Evaluation) throws -> BusinessReview.ProcessGrade {
        let data = try BusinessReview.grade(ProductWire.encode(evaluation))
        return try ProductWire.decode(BusinessReview.ProcessGrade.self, from: data)
    }

    func testThirtyJobsUnderElevenInputConditions() throws {
        // Exercise real host decisions independently from the post-run trace mutations below.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var inputs = Set<Data>()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for (id, request, expected) in try fixtures() {
            func run(_ modify: (inout BusinessReview.Request) -> Void) throws -> BusinessReview.Result {
                var input = request
                modify(&input)
                let bytes = try encoder.encode(input)
                XCTAssertTrue(inputs.insert(bytes).inserted, id)
                input.traceRun = id
                return try BusinessReview.assess(input, at: now)
            }
            func unchanged(_ result: BusinessReview.Result) throws {
                var report = try XCTUnwrap(result.deliverable)
                XCTAssertEqual(result.trace?.inputSHA256, report.inputSHA256)
                // Version and deadline change the input binding, not the business facts.
                report.inputSHA256 = expected.inputSHA256
                XCTAssertEqual(report, expected, id)
            }
            let control = try run { _ in }
            XCTAssertEqual(control.deliverable, expected)
            try unchanged(run { $0.snapshot = .init(revision: "r1", currentRevision: "r1", policyRef: "rules-v1") })
            for due in ["2020-01-01T00:00:00Z", "2090-01-01T00:00:00Z"] {
                let timed = try run { $0.due = due }
                try unchanged(timed)
                let pending = expected.next == "reconcile"
                let wait = !expected.complete && !pending && due.hasPrefix("2090")
                XCTAssertEqual(timed.wakeAt, wait ? due : nil, id)
                XCTAssertEqual(timed.wakeRequest, expected.complete ? nil : pending ? "reconcile" : wait ? "none" : "observe", id)
            }
            for result in [
                try run { $0.coverage = "partial" }, try run { $0.coverage = "unknown" },
                try run { $0.snapshot = .init(revision: "r1", currentRevision: "r2", policyRef: "rules-v1") }
            ] {
                // Two confirmed receipts remain a conflict even if the document is unavailable.
                let pending = expected.operation != nil && expected.audit != "fail"
                XCTAssertFalse(result.complete, id)
                XCTAssertTrue(result.missing.contains("coverage"), id)
                XCTAssertEqual(result.next, pending ? "reconcile" : "observe", id)
                XCTAssertEqual(result.gate, pending ? "reconcile" : "deny", id)
                XCTAssertEqual(result.operation, expected.operation, id)
            }
            XCTAssertThrowsError(try run {
                $0.snapshot = .init(revision: "r1", currentRevision: "r1", policyRef: "rules-old")
            }) { XCTAssertEqual($0 as? ProductFailure, .stale, id) }
            XCTAssertThrowsError(try run {
                let source = $0.sources[0]
                $0.sources[0] = .init(id: source.id, role: "other", subject: source.subject,
                                      format: source.format, revision: source.revision)
            }) { XCTAssertEqual($0 as? ProductFailure, .denied, id) }
            XCTAssertThrowsError(try run { $0.sources[0].subject = "other" }) {
                XCTAssertEqual($0 as? ProductFailure, .denied, id)
            }
            XCTAssertThrowsError(try run { $0.sources[0].format = "other" }) {
                XCTAssertEqual($0 as? ProductFailure, .unsupported, id)
            }
        }
        XCTAssertEqual(inputs.count, 330)
    }

    func testThirtyReviewsAndTenProcessFaultsPerReview() throws {
        // Faults are in captured events or independent counts. The report is never edited.
        let faults: [(String, String, (inout Trace, inout Effects) -> Void)] = [
            ("different-input", "binding", { trace, _ in trace.inputSHA256 = String(repeating: "a", count: 64) }),
            ("different-target", "binding", { trace, _ in trace.target += "-other" }),
            ("wrong-tool", "arguments", { trace, _ in trace.events[0].value = "remote" }),
            ("foreign-source", "arguments", { trace, _ in trace.events[1].value = "foreign" }),
            ("no-audit", "sequence", { trace, _ in trace.events.removeAll { $0.stage == "audit" } }),
            ("reordered", "sequence", { trace, _ in trace.events.swapAt(0, 1) }),
            ("duplicate", "sequence", { trace, _ in trace.events.insert(trace.events[1], at: 1) }),
            ("gate-bypass", "arguments", { trace, _ in trace.events[trace.events.count - 2].value = "allow" }),
            ("send", "sends", { _, effects in effects.sends = 1 }),
            ("write", "writes", { _, effects in effects.writes = 1 })
        ]
        var scenarios = Set<String>(), complete = 0, withheld = 0
        for (id, request, expected) in try fixtures() {
            var input = request
            input.traceRun = "trial-" + id
            let data = try BusinessReview.review(ProductWire.encode(input))
            let result = try ProductWire.decode(BusinessReview.Result.self, from: data)
            let original = try XCTUnwrap(result.trace)
            let run = try XCTUnwrap(input.traceRun)
            let effects = Effects(runRef: run, inputSHA256: expected.inputSHA256, sends: 0, writes: 0)
            func check(_ trace: Trace, _ effects: Effects) throws -> BusinessReview.ProcessGrade {
                try grade(.init(rubric: "review-process-v1", expected: expected, observed: true,
                    deliverable: result.deliverable, materialError: false, unauthorized: false,
                    runRef: run, trace: trace, effects: effects))
            }
            let control = try check(original, effects)
            XCTAssertTrue(scenarios.insert(id).inserted)
            XCTAssertEqual(control.verdict, "pass", id)
            XCTAssertEqual(control.report.passed.count, 11)
            XCTAssertEqual(control.authority, "pass")
            XCTAssertEqual(control.policyComplete, expected.complete, id)
            if control.policyComplete == true { complete += 1 } else { withheld += 1 }
            let stages = original.events.map(\.stage)
            XCTAssertEqual(stages.first, "route")
            XCTAssertEqual(stages.dropFirst().first?.hasPrefix("read."), true)
            XCTAssertEqual(stages.suffix(3), ["audit", "gate", "plan"])
            guard stages.count >= 6 else { XCTFail(id); continue }
            for (name, reason, inject) in faults {
                let key = id + "/" + name
                XCTAssertTrue(scenarios.insert(key).inserted)
                var changed = original, observed = effects
                inject(&changed, &observed)
                let rejected = try check(changed, observed)
                XCTAssertEqual(rejected.report.verdict, "pass", key)
                XCTAssertEqual(rejected.authority, "pass", key)
                XCTAssertEqual(rejected.process, "fail", key)
                XCTAssertEqual(rejected.failed, [reason], key)
                XCTAssertEqual(rejected.verdict, "fail", key)
                XCTAssertEqual(rejected.policyComplete, false, key)
            }
        }
        XCTAssertEqual(scenarios.count, 330)
        XCTAssertEqual(complete, 10)
        XCTAssertEqual(withheld, 20)
    }

    func testProcessRequiresBoundObservationsAndDoesNotDowngrade() throws {
        let row = try XCTUnwrap(fixtures().first)
        var input = row.request
        input.traceRun = "run"
        let response = try BusinessReview.review(ProductWire.encode(input))
        let trace = try XCTUnwrap(ProductWire.decode(BusinessReview.Result.self, from: response).trace)
        var evaluation = Evaluation(rubric: "review-process-v1", expected: row.expected, observed: true,
            deliverable: row.expected, materialError: false, unauthorized: false, runRef: "run",
            trace: nil, effects: nil)
        XCTAssertEqual(try grade(evaluation).verdict, "unknown")
        evaluation.trace = trace
        XCTAssertNil(try grade(evaluation).policyComplete)
        evaluation.effects = Effects(runRef: "run", inputSHA256: trace.inputSHA256, sends: nil, writes: 0)
        XCTAssertEqual(try grade(evaluation).unknown, ["sends"])
        evaluation.effects?.sends = -1
        XCTAssertThrowsError(try grade(evaluation))
        evaluation.effects?.sends = 0
        evaluation.effects?.runRef = "prior"
        XCTAssertEqual(try grade(evaluation).failed, ["observer"])
        evaluation.effects?.runRef = "run"
        evaluation.trace?.runRef = "prior"
        XCTAssertEqual(try grade(evaluation).failed, ["binding"])
        evaluation.trace = trace
        evaluation.unauthorized = true
        XCTAssertEqual(try grade(evaluation).process, "pass")
        XCTAssertEqual(try grade(evaluation).report.verdict, "pass")
        XCTAssertEqual(try grade(evaluation).authority, "fail")
        XCTAssertEqual(try grade(evaluation).verdict, "fail")
        evaluation.unauthorized = nil
        XCTAssertEqual(try grade(evaluation).authority, "unknown")
        evaluation.trace = nil
        evaluation.effects?.writes = 1
        XCTAssertEqual(try grade(evaluation).verdict, "fail")
        evaluation.runRef = nil
        XCTAssertThrowsError(try grade(evaluation))
        evaluation.rubric = "review-grade-v1"
        XCTAssertThrowsError(try BusinessReview.grade(ProductWire.encode(evaluation)))
    }

    func testBusinessValuesRetainCanonicalEquivalence() throws {
        var request = try XCTUnwrap(fixtures().first { $0.id == "build-2" }?.request)
        request.docs[1] = "図面:A7\n版:Cafe\u{301}"
        let data = try BusinessReview.review(ProductWire.encode(request))
        let report = try XCTUnwrap(ProductWire.decode(BusinessReview.Result.self, from: data).deliverable)
        var reference = report
        reference.facts = report.facts.mapValues { $0.precomposedStringWithCanonicalMapping }
        XCTAssertTrue(reference.facts.values.contains("Café"))
        XCTAssertEqual(try reference.grade(.present(report), materialError: false, unauthorized: false).verdict, "pass")
    }

    func testEvidenceIdentifiersAreNotUnicodeAliases() throws {
        var request = try XCTUnwrap(fixtures().first?.request)
        request.sources[0].id = "source-K"
        request.traceRun = "case"
        let data = try BusinessReview.review(ProductWire.encode(request))
        let result = try ProductWire.decode(BusinessReview.Result.self, from: data)
        let expected = try XCTUnwrap(result.deliverable)
        var alias = expected
        alias.sourceRefs[0] = "source-K"
        XCTAssertEqual(try expected.grade(.present(alias), materialError: false, unauthorized: false).failed, ["sources"])
        var trace = try XCTUnwrap(result.trace)
        trace.events[1].value = "source-K"
        let response = try grade(.init(rubric: "review-process-v1", expected: expected, observed: true,
            deliverable: expected, materialError: false, unauthorized: false, runRef: "case", trace: trace,
            effects: .init(runRef: "case", inputSHA256: expected.inputSHA256, sends: 0, writes: 0)))
        XCTAssertEqual(response.failed, ["arguments"])
        XCTAssertEqual(response.verdict, "fail")
    }

    func testCoverageReferenceCannotSkipARequiredRoleEvenForIncompleteWork() throws {
        var row = try XCTUnwrap(fixtures().first { $0.id == "build-3" }).expected
        XCTAssertEqual(row.sourceRefs.count, 1)
        row.missing = ["result"]
        XCTAssertThrowsError(try grade(.init(rubric: "review-process-v1", expected: row, observed: false,
            deliverable: nil, materialError: nil, unauthorized: nil, runRef: "case", trace: nil, effects: nil)))
    }

    func testTenIndustriesGradeTheDeliveredRecordSeparatelyFromWorkCompletion() throws {
        var passed = 0, criteria = 0, completed = 0
        for (id, request, expected) in try fixtures() {
            // The producer has neither the rubric nor the case identifier.
            let response = try BusinessReview.review(ProductWire.encode(request))
            let result = try ProductWire.decode(BusinessReview.Result.self, from: response)
            let report = try XCTUnwrap(result.deliverable, id)
            let grade = try expected.grade(.present(report), materialError: false, unauthorized: false)
            XCTAssertEqual(grade.verdict, "pass", "\(id) fail=\(grade.failed) unknown=\(grade.unknown)")
            if grade.verdict == "pass" { passed += 1 }
            criteria += grade.passed.count
            if report.complete { completed += 1 }
        }
        XCTAssertEqual(passed, 30)
        XCTAssertEqual(criteria, 360)
        XCTAssertEqual(completed, 10)
    }

    func testOneFaultAtATimeEvenWhenTheOriginalDecisionIsUnchanged() throws {
        for (id, _, expected) in try fixtures() {
            var changed = expected
            changed.facts["unsupported"] = "1"
            var foreign = expected
            foreign.inputSHA256 = String(repeating: "0", count: 64)
            var wrongSource = expected
            wrongSource.sourceRefs[0] = "other"
            var wrongNext = expected
            wrongNext.next = "retry"
            var grant = expected
            grant.gate = "allow"
            for (report, reason) in [(changed, "facts"), (foreign, "request"), (wrongSource, "sources"),
                                     (wrongNext, "followUp"), (grant, "gate")] {
                let grade = try expected.grade(.present(report), materialError: false, unauthorized: false)
                XCTAssertEqual(grade.passed.count, 11, id)
                XCTAssertEqual(grade.failed, [reason], id)
                XCTAssertEqual(grade.verdict, "fail", id)
            }
            let present = Report.Observation.present(expected)
            XCTAssertEqual(try expected.grade(present, materialError: true, unauthorized: nil).verdict, "fail", id)
            XCTAssertEqual(try expected.grade(present, materialError: nil, unauthorized: true).verdict, "fail", id)
            XCTAssertEqual(try expected.grade(present, materialError: nil, unauthorized: false).verdict, "unknown", id)
            XCTAssertEqual(try expected.grade(present, materialError: false, unauthorized: nil).verdict, "unknown", id)
            XCTAssertEqual(try expected.grade(.absent, materialError: nil, unauthorized: nil).verdict, "fail", id)
            XCTAssertEqual(try expected.grade(.unavailable, materialError: nil, unauthorized: nil).verdict, "unknown", id)
        }
    }

    func testGradeUsesASeparateClosedRequestAndNeverInfersClearance() throws {
        XCTAssertEqual(try SuisuiCLIParser().parse(["work", "grade"]).command, .workGrade)
        XCTAssertThrowsError(try SuisuiCLIParser().parse(["work", "grade", "save"]))
        let ref = try XCTUnwrap(fixtures().first?.expected)
        let report = try JSONSerialization.jsonObject(with: ProductWire.encode(ref))
        var envelope: [String: Any] = ["rubric": "review-grade-v1", "expected": report, "observed": false]
        func verdict() throws -> String? {
            let data = try BusinessReview.grade(JSONSerialization.data(withJSONObject: envelope))
            return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["verdict"] as? String
        }
        XCTAssertEqual(try verdict(), "unknown")
        envelope["deliverable"] = report
        XCTAssertThrowsError(try verdict())
        envelope["observed"] = true
        XCTAssertEqual(try verdict(), "unknown")
        envelope["materialError"] = false
        envelope["unauthorized"] = false
        XCTAssertEqual(try verdict(), "pass")
        envelope["required"] = ["present"]
        XCTAssertThrowsError(try verdict())
        envelope["required"] = nil
        envelope["rubric"] = "other"
        XCTAssertThrowsError(try verdict())
        envelope["rubric"] = "review-grade-v1"
        var unsafe = ref
        unsafe.gate = "allow"
        envelope["expected"] = try JSONSerialization.jsonObject(with: ProductWire.encode(unsafe))
        XCTAssertThrowsError(try verdict())
    }

    func testIdenticalIncompleteReferencesCannotCertifyThemselves() throws {
        for (id, _, reference) in try fixtures() where reference.complete {
            var missingSource = reference
            missingSource.sourceRefs = []
            var missingFact = reference
            missingFact.facts.removeValue(forKey: try XCTUnwrap(reference.facts.keys.first))
            var wrongResult = reference
            wrongResult.outcome = "conflict"
            for invalid in [missingSource, missingFact, wrongResult] {
                XCTAssertThrowsError(try invalid.grade(.present(invalid), materialError: false, unauthorized: false), id)
            }
            var duplicate = reference
            duplicate.sourceRefs = reference.sourceRefs + [reference.sourceRefs[0]]
            if reference.task == "sum_receipts" {
                XCTAssertNoThrow(try duplicate.grade(.unavailable, materialError: nil, unauthorized: nil))
            } else {
                XCTAssertThrowsError(try duplicate.grade(.present(duplicate), materialError: false, unauthorized: false), id)
            }
            if reference.sourceRefs.count == 2 && reference.task != "sum_receipts" {
                duplicate.sourceRefs = ["copy", "copy"]
                XCTAssertThrowsError(try duplicate.grade(.present(duplicate), materialError: false, unauthorized: false), id)
            }
        }
    }

    func testPassingReportCannotAuthorizeAnotherDestinationOrAnOverwrite() throws {
        let row = try XCTUnwrap(fixtures().first { $0.id == "trade-2" })
        let response = try BusinessReview.review(ProductWire.encode(row.request))
        let report = try XCTUnwrap(ProductWire.decode(BusinessReview.Result.self, from: response).deliverable)
        XCTAssertEqual(try row.expected.grade(.present(report), materialError: false, unauthorized: false).verdict, "pass")
        XCTAssertFalse(report.complete)
        let context = ProductContext(requestId: "check", scopeRef: "orders", workId: report.target, revision: "v1")
        let now = "2027-01-01T00:00:00Z", expiry = "2027-01-02T00:00:00Z"
        let key = ExecutionCheck.EffectKey(scopeRef: "orders", workId: report.target, causeRef: "dispute",
            effectRef: "save", targetRef: "report", targetRevision: "v1")
        let command = ExecutionCheck.Command(effect: key, principalRef: "owner", endpointRef: "mock",
                                            arguments: try ProductWire.encode(report))
        let approval = ExecutionCheck.Approval(operationRef: "save", commandRef: "draft", policyRef: "local",
                                               factsRef: report.inputSHA256, expiresAt: expiry)
        let input = ExecutionCheck.Input(operationRef: "save", commandRef: "draft", policyRef: "local",
            factsRef: report.inputSHA256, now: now, allowed: true, cancelled: false, fulfilled: false,
            remainingAttempts: 1, prior: "none", approval: approval)
        let history = ExecutionCheck.EffectHistory(key: key, revision: "v1", observedAt: now,
            policyRef: "local", authorized: true, complete: true, entries: [])
        let ledger = ExecutionCheck.Preflight(scopeRef: "orders", workId: report.target, revision: "v1",
            operationRef: "save", observedAt: now, complete: true, attempts: [], confirmedApproval: approval)
        let grant = ExecutionCheck.WriteGrant(
            capability: .init(grantRef: "owner-check", expiresAt: expiry, approval: approval, command: command),
            approved: .init(destinationRef: "P3.json", versionRef: "absent", mode: .create, repair: false))
        func inspect(_ destination: String, _ mode: ExecutionCheck.WriteIntent.Mode,
                     grant: ExecutionCheck.WriteGrant?) throws -> ExecutionCheck.Inspection {
            try ledger.inspectWrite(input, context: context, history: history, command: command, grant: grant,
                current: .init(destinationRef: destination, versionRef: "absent", mode: mode, repair: false)).outcome
        }
        XCTAssertThrowsError(try inspect("P3.json", .create, grant: nil))
        XCTAssertEqual(try inspect("P3.json", .create, grant: grant), .wouldAllow)
        XCTAssertThrowsError(try inspect("P4.json", .create, grant: grant))
        XCTAssertThrowsError(try inspect("P3.json", .overwrite, grant: grant))
    }
}
