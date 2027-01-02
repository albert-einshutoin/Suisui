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
