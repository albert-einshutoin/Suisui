import XCTest
@testable import SuisuiCore

final class BusinessReviewTests: XCTestCase {
    struct Case: Decodable {
        let id: String
        let input: BusinessReview.Request
        let expect, next, gate, audit: String
        let complete: Bool
    }

    func testIndustryReviewsUseOnlyProductInput() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "industry-reviews", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertEqual(Set(cases.map(\.id)).count, 30)
        XCTAssertEqual(Dictionary(grouping: cases, by: \.input.task).values.map(\.count).sorted(),
                       Array(repeating: 3, count: 10))
        for row in cases {
            let response = try BusinessReview.review(ProductWire.encode(row.input))
            let result = try JSONDecoder().decode(BusinessReview.Result.self, from: response)
            XCTAssertEqual(result.outcome, row.expect, row.id)
            XCTAssertNotEqual(result.gate, "allow", row.id)
            XCTAssertEqual(result.complete, row.complete, row.id)
            XCTAssertEqual(result.next, row.next, row.id)
            XCTAssertEqual(result.gate, row.gate, row.id)
            XCTAssertEqual(result.audit, row.audit, row.id)
        }
    }

    func testClosedInputAndReadOnlyCommand() throws {
        XCTAssertEqual(try SuisuiCLIParser().parse(["work", "review"]).command, .workReview)
        XCTAssertThrowsError(try SuisuiCLIParser().parse(["work", "review", "send"]))
        for invalid in [
            #"{"task":"check_slot","request":"9時〜11時","docs":[],"expect":"available"}"#,
            #"{"task":"match_invoice","task":"review_return","request":"x","docs":[]}"#,
            #"{"task":"run","request":"send","docs":["doc"]}"#,
            #"{"task":"review_return","request":"x","docs":[],"approved":true}"#
        ] {
            XCTAssertThrowsError(try BusinessReview.review(Data(invalid.utf8)))
        }
    }

    func testDeliverableIsOptInAndBoundToExactEvidence() throws {
        func output(_ version: String?, amount: Int) throws -> [String: Any] {
            var input = try XCTUnwrap(JSONSerialization.jsonObject(with: ProductWire.encode(fixture("trade-1"))) as? [String: Any])
            input["deliverableVersion"] = version
            input["docs"] = ["注文:P3\n金額:\(amount) 円\n数量:3 個", "注文:P3\n金額:\(amount) JPY\n数量:3 個"]
            let data = try BusinessReview.review(JSONSerialization.data(withJSONObject: input))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        XCTAssertNil(try output(nil, amount: 12_000)["deliverable"])
        XCTAssertThrowsError(try output("review-v2", amount: 12_000))
        let first = try XCTUnwrap(output("review-v1", amount: 12_000)["deliverable"] as? [String: Any])
        let second = try XCTUnwrap(output("review-v1", amount: 14_000)["deliverable"] as? [String: Any])
        XCTAssertEqual(first["outcome"] as? String, "consistent")
        XCTAssertEqual(second["outcome"] as? String, "consistent")
        XCTAssertNotEqual(first["inputSHA256"] as? String, second["inputSHA256"] as? String)
        XCTAssertFalse(String(describing: first).contains("注文:P3"))
    }

    func testReviewGroupsOneOwnerQuestionAcrossProductsWithoutClosingOnRead() throws {
        let data = Data(#"""
        {
          "task":"sum_receipts","request":"10個","target":"delivery-8","coverage":"complete",
          "docs":["受領:A\n数量:10 個"],"sources":[{"id":"file-A","role":"receipt","subject":"delivery-8"}],
          "snapshot":{"revision":"r1","currentRevision":"r1","policyRef":"rules-v1"},
          "decisions":{"scope":"warehouse","complete":true,"records":[],"originals":[],"needs":[
            {"topic":"rounding","product":"Yomikaji","kind":"choice","read":true},
            {"topic":"rounding","product":"SenseLint","kind":"choice","read":false}
          ]}
        }
        """#.utf8)
        let result = try JSONDecoder().decode(BusinessReview.Result.self, from: BusinessReview.review(data))
        XCTAssertEqual(result.next, "ask")
        XCTAssertFalse(result.complete)
        XCTAssertNotEqual(result.gate, "allow")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: ProductWire.encode(result)) as? [String: Any])
        let decisions = try XCTUnwrap(body["decisions"] as? [String: Any])
        XCTAssertEqual(decisions["ask"] as? [String], ["rounding"])
    }

    private func fixture(_ id: String) throws -> BusinessReview.Request {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "industry-reviews", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        return try XCTUnwrap(cases.first { $0.id == id }?.input)
    }

    private func run(_ input: BusinessReview.Request) throws -> BusinessReview.Result {
        try BusinessReview.assess(input, at: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testHostRequirementsPrecedeAgreementAndPartialEvidenceNeverFinishes() throws {
        for id in ["trade-1", "shop-1", "factory-1", "build-1"] {
            var input = try fixture(id)
            input.target = "other"
            let wrong = try run(input)
            XCTAssertFalse(wrong.complete)
            XCTAssertNotEqual(wrong.gate, "reapprove")
            input = try fixture(id)
            input.sources[1].id = input.sources[0].id
            XCTAssertEqual(try run(input).outcome, "incomplete")
        }
        for id in ["school-1", "room-1", "ship-1", "trade-1"] {
            var input = try fixture(id)
            input.coverage = "partial"
            XCTAssertEqual(try run(input).next, "observe")
        }
        var meeting = try fixture("ad-1")
        meeting.date = "2025-12-24"
        XCTAssertEqual(try run(meeting).outcome, "stale")
        var edition = try fixture("build-1")
        edition.edition = "4"
        XCTAssertFalse(try run(edition).complete)
    }

    func testSettlementKeepsOperationWithoutCoverageOrEvidence() throws {
        var event = try fixture("event-1")
        event.docs = ["試行:t1\n受理:r1,r2"]
        let disputed = try run(event)
        XCTAssertEqual(disputed.next, "reconcile")
        XCTAssertEqual(disputed.audit, "unknown")
        XCTAssertEqual(disputed.operation, "t1")
        event.ledger = nil
        XCTAssertEqual(try run(event).outcome, "reconcile")
        event = try fixture("event-2")
        event.coverage = "partial"
        XCTAssertEqual(try run(event).operation, "t1")
        event.coverage = "unknown"
        event.docs = []
        event.sources = []
        let held = try run(event)
        XCTAssertEqual(held.next, "reconcile")
        XCTAssertEqual(held.operation, "t1")
        XCTAssertEqual(held.gate, "reconcile")
        XCTAssertEqual(held.audit, "unknown")
        event = try fixture("event-1")
        event.ledger?.stateRef = "attempts"
        XCTAssertThrowsError(try run(event))
        event = try fixture("event-1")
        event.ledger?.operationRef = "other"
        XCTAssertThrowsError(try run(event))
        var qa = try fixture("dev-1")
        qa.verification = nil
        XCTAssertEqual(try run(qa).outcome, "uncertain")
    }

    func testUnseenAmountsIDsOrderingAndRetry() throws {
        var replay = try fixture("ship-2")
        replay.sources[1].id = replay.sources[0].id
        XCTAssertEqual(try run(replay).outcome, "remaining_5")
        replay.docs[1] = "受領:R2\n数量:5 個"
        XCTAssertEqual(try run(replay).outcome, "conflicting_receipt")
        var shipment = try fixture("ship-1")
        shipment.docs.reverse()
        shipment.sources.reverse()
        shipment.request = "17個"
        XCTAssertEqual(try run(shipment).outcome, "remaining_7")
        shipment.docs[1] = "受領:R2\n数量:9 個"
        XCTAssertEqual(try run(shipment).outcome, "conflicting_receipt")
        shipment.docs[1] = "出荷:foreign\n受領:R3\n数量:11 個"
        XCTAssertThrowsError(try run(shipment))
        shipment.sources[0].subject = "other"
        XCTAssertThrowsError(try run(shipment))
        var mass = try fixture("factory-1")
        mass.docs[1] = "ロット:L1\n数量:2.125 kg"
        XCTAssertEqual(try run(mass).outcome, "over_125g")
        var slot = try fixture("room-3")
        slot.target = "B"
        XCTAssertEqual(try run(slot).outcome, "overlap")
        slot.request = "11時30分〜12時"
        XCTAssertEqual(try run(slot).outcome, "available")
        var roster = try fixture("school-1")
        roster.request = "名簿E4・E8・E9"
        roster.docs = ["提出:E8"]
        XCTAssertEqual(try run(roster).outcome, "E4,E9")
        var order = try fixture("shop-1")
        order.due = "2030-01-01T00:00:00Z"
        let result = try run(order)
        XCTAssertEqual(result.wakeAt, order.due)
        XCTAssertEqual(result.wakeRequest, "none")
        order.due = "2026-01-01T00:00:00Z"
        let due = try run(order)
        XCTAssertNil(due.wakeAt)
        XCTAssertEqual(due.wakeRequest, "observe")
        XCTAssertEqual(due.gate, "reapprove")
        var pending = try fixture("event-2")
        pending.due = "2030-01-01T00:00:00Z"
        XCTAssertEqual(try run(pending).wakeRequest, "reconcile")
        XCTAssertEqual(result.missing, ["approval"])
        XCTAssertEqual(result.owner, "returns")
        XCTAssertFalse(result.complete)
    }

    func testIncompleteParametersCannotBeReadAsSmallerValidOnes() throws {
        for (id, request) in [("ship-1", "3.10個"), ("ship-1", "-10個"), ("room-1", "110時〜11時"),
                              ("room-1", "10時〜11時半"), ("room-1", "午後1時〜3時"),
                              ("ad-1", "新作発表会の12月24日・第3版と第4版を確認")] {
            var sample = try fixture(id)
            sample.request = request
            XCTAssertThrowsError(try run(sample))
        }
        var list = try fixture("school-1")
        list.request = "名簿S1・S2・S3,S4"
        XCTAssertFalse(try run(list).complete)
    }

    func testTabularExportsFollowTheSameRulesAcrossIndustries() throws {
        let samples: [(String, [String], String)] = [
            ("ad-1", ["Revision\tTitle\tDate\r\n3\t新作発表会\t2026-12-24\r\n"], "suppress"),
            ("build-1", ["Drawing\tRevision\nA7\t3", "版\t図面\n3\tA7"], "consistent"),
            ("trade-1", ["Order\tAmount\tQuantity\nP3\t2,413 JPY\t12 個",
                         "数量\t注文\t金額\n12 個\tP3\t2413 円"], "consistent"),
            ("factory-1", ["Lot\tQuantity\nL1\t2 kg", "数量\tロット\n1983 g\tL1"], "short_17g"),
            ("ship-1", ["Receipt\tQuantity\nS9\t7 個", "数量\t受領\n3 個\tS8"], "complete"),
            ("shop-1", ["Order\tAmount\tQuantity\nO1\t123 EUR\t1 個",
                        "金額\t数量\t注文\n123 EUR\t1 個\tO1"], "approval"),
            ("room-1", ["End\tRoom\tStart\n10:32\tA\t10:04"], "overlap"),
            ("school-1", ["Submitted\nS3,S1"], "S2"),
            ("dev-1", ["Report\tArtifact\tTested\nproof\tr2\tr2"], "release"),
            ("event-1", ["ReceiptID\tAttempt\nr1\tt1"], "confirmed")
        ]
        for (id, rows, outcome) in samples {
            var input = try fixture(id)
            input.docs = rows
            for i in input.sources.indices { input.sources[i].format = "tsv-v1" }
            let result = try BusinessReview.review(ProductWire.encode(input))
            let review = try ProductWire.decode(BusinessReview.Result.self, from: result)
            XCTAssertEqual(review.outcome, outcome, id)
            XCTAssertNotEqual(review.gate, "allow", id)
        }
    }

    func testTableHeadersCardinalityProvenanceAndPolicyAreClosed() throws {
        var trade = try fixture("trade-1")
        trade.sources[0].format = "tsv-v1"
        for broken in ["Order\t注文\tQuantity\nP3\tP3\t3 個", "Order\tQuantity\nP3",
                       "Order\tAmount\nP3\t4 円\nP3\t5 円", "Order\tOther\nP3\t3 個",
                       "Order\tAmount\nP3\t", "Order\tAmount\nP3\t12,00 円"] {
            trade.docs[0] = broken
            XCTAssertThrowsError(try run(trade), broken)
        }
        trade.docs[0] = "Order\tAmount\tQuantity\nP3\t12000 JPY\t3 個"
        trade.sources[0].format = "unknown"
        XCTAssertThrowsError(try run(trade))
        trade.sources[0].format = "tsv-v1"
        trade.snapshot = .init(revision: "r1", currentRevision: "r2", policyRef: "rules-v1")
        XCTAssertEqual(try run(trade).next, "observe")
        trade.snapshot?.revision = "r2"
        trade.snapshot?.policyRef = "rules-old"
        XCTAssertThrowsError(try run(trade))
        trade.snapshot?.policyRef = "rules-v1"
        for i in trade.sources.indices { trade.sources[i].revision = "x1" }
        trade.originals = trade.sources.map {
            .init(source: $0.id, role: $0.role, origin: $0.id, authority: $0.role,
                  revision: "x1", value: "P3", target: "P3")
        }
        XCTAssertTrue(try run(trade).complete)
        trade.originals?[1].revision = "x0"
        XCTAssertFalse(try run(trade).complete)
        trade.originals?[1].revision = "x1"
        trade.originals?[1].origin = trade.sources[0].id
        XCTAssertFalse(try run(trade).complete)
        trade.originals?[1].origin = trade.sources[1].id
        trade.originals?[1].authority = trade.sources[0].role
        XCTAssertFalse(try run(trade).complete)
    }

    func testCrossHostRecoveryKeepsUnsettledOperationAndRejectsRollback() throws {
        var event = try fixture("event-1")
        let prior = ResumePolicy.State(state: "reconciling", remainingSteps: 0, operationRef: "t1")
        event.snapshot = .init(revision: "r1", currentRevision: "r1", policyRef: "rules-v1")
        event.ledgerRevision = "r1"
        event.handoff = .init(target: event.target, runRef: try XCTUnwrap(event.ledger?.runRef), revision: "r1",
                              previous: prior, restored: prior)
        let accepted = try run(event)
        XCTAssertTrue(accepted.complete)
        XCTAssertEqual(accepted.recovered, .init(state: "done", remainingSteps: 0))
        for lost in [true, false] {
            var held = event
            if lost {
                held.ledger = nil
                held.ledgerRevision = nil
            } else {
                held.snapshot?.currentRevision = "r2"
            }
            let result = try run(held)
            XCTAssertEqual(result.recovered, prior)
            XCTAssertEqual(result.next, "reconcile")
            XCTAssertEqual(result.gate, "reconcile")
        }
        var changed = event
        changed.snapshot = .init(revision: "r2", currentRevision: "r2", policyRef: "rules-v1")
        XCTAssertThrowsError(try run(changed))
        changed.handoff?.revision = "r2"
        XCTAssertThrowsError(try run(changed))
        event.handoff?.restored.remainingSteps = 1
        XCTAssertThrowsError(try run(event))
        event.handoff?.restored = prior
        event.handoff?.restored.operationRef = "different"
        XCTAssertThrowsError(try run(event))
        event.handoff?.restored = prior
        event.ledger?.runRef = "other"
        XCTAssertThrowsError(try run(event))
    }
}

extension BusinessReviewTests {
    private typealias Log = BusinessReview.DecisionLog
    private typealias Entry = BusinessReview.Decision

    private func request(_ id: String = "ship-1") throws -> BusinessReview.Request {
        var input = try fixture(id)
        input.snapshot = .init(revision: "r1", currentRevision: "r1", policyRef: "rules-v1")
        input.decisions = Log(scope: "work", complete: true, records: [],
            needs: Log.Need.Product.allCases.map { .init(topic: "priority", product: $0, kind: .choice, read: true, handled: true) },
            originals: [])
        return input
    }

    private func decision(_ input: BusinessReview.Request, id: String = "d1", topic: String = "priority") -> Entry {
        .init(id: id, scope: "work", task: input.task, target: input.target, revision: "r1", policyRef: "rules-v1",
              topic: topic, value: "quality", decidedBy: "owner", evidenceRef: "original-" + id,
              reasonRef: "contract", impactRef: "local", reversible: true,
              validFrom: "2026-01-01T00:00:00Z", validUntil: "2030-01-01T00:00:00Z")
    }

    func testDecisionJournalNeverGrantsApprovalOrSettlesAnUnknownOperation() throws {
        for id in ["shop-1", "event-2"] {
            var input = try request(id)
            let row = decision(input)
            input.decisions?.records = [row]
            input.decisions?.append = [row]
            input.decisions?.originals = [row]
            let result = try run(input)
            XCTAssertEqual(result.decisions?.records, [row])
            XCTAssertEqual(result.gate, id == "shop-1" ? "reapprove" : "reconcile")
            XCTAssertFalse(result.complete)
            if id == "event-2" {
                XCTAssertEqual(result.next, "reconcile")
                XCTAssertEqual(result.operation, "t1")
                XCTAssertEqual(result.decisions?.reused, [])
            }
            var changed = row
            changed.value = "speed"
            input.decisions?.append = [changed]
            XCTAssertThrowsError(try run(input))
            input.decisions?.append = nil
            input.decisions?.originals = [changed]
            XCTAssertThrowsError(try run(input))
        }
    }

    func testDecisionImpactDoesNotReviveRetiredParentsOrAffectIndependentTopics() throws {
        var input = try request()
        let old = decision(input)
        var correction = decision(input, id: "d2")
        correction.supersedes = ["d1"]
        correction.value = "speed"
        var child = decision(input, id: "d3", topic: "schedule")
        child.dependsOn = ["d1"]
        let independent = decision(input, id: "d4", topic: "format")
        input.decisions?.needs += [.init(topic: "schedule", product: .NemuOki, kind: .choice, read: true),
                                   .init(topic: "format", product: .Mochiwaza, kind: .choice, read: false)]
        func assess(_ entries: [Entry]) throws -> BusinessReview.DecisionReport {
            input.decisions?.records = entries
            input.decisions?.originals = entries.reversed()
            let result = try run(input)
            return try XCTUnwrap(result.decisions)
        }
        let result = try assess([child, correction, independent, old])
        XCTAssertEqual(result.invalidated, ["d1", "d3"])
        XCTAssertEqual(result.reused.sorted(), ["d2", "d4"])
        XCTAssertEqual(result.verify, ["schedule"])
        correction.validUntil = "2026-12-31T00:00:00Z"
        XCTAssertEqual(try assess([old, correction, child, independent]).reused, ["d4"])
        correction.supersedes = []
        correction.validUntil = old.validUntil
        let conflict = try assess([child, old, independent, correction])
        XCTAssertEqual(conflict.ask, ["priority"])
        XCTAssertEqual(conflict.reused, ["d4"])
        XCTAssertEqual(conflict.verify, ["schedule"])
        correction.dependsOn = ["d3"]
        child.dependsOn = ["d2"]
        let cycle = try assess([child, correction, independent])
        XCTAssertEqual(cycle.reused, ["d4"])
        XCTAssertEqual(cycle.verify.sorted(), ["priority", "schedule"])
        let gap = try assess([child, independent])
        XCTAssertEqual(gap.reused, ["d4"])
        XCTAssertEqual(gap.verify, ["schedule"])
        correction.scope = "other"
        XCTAssertThrowsError(try assess([correction]))
    }

    func testStaleLogKeepsPendingOperationAndMissingOriginalsDoNotAsk() throws {
        var pending = try request("event-2")
        pending.snapshot?.currentRevision = "r2"
        let held = try run(pending)
        XCTAssertEqual(held.next, "reconcile")
        XCTAssertEqual(held.operation, "t1")
        XCTAssertEqual(held.decisions?.verify, ["priority"])
        var input = try request()
        input.decisions?.originals = nil
        let unknown = try run(input)
        XCTAssertEqual(unknown.next, "observe")
        XCTAssertEqual(unknown.decisions?.ask, [])
        XCTAssertEqual(unknown.decisions?.verify, ["priority"])
    }

    func testCyclicBranchCannotHideExpiryFromItsValidSibling() throws {
        var input = try request()
        var a = decision(input, id: "a")
        var b = decision(input, id: "b", topic: "quote")
        var c = decision(input, id: "c", topic: "terms")
        var d = decision(input, id: "d", topic: "pricing")
        let e = decision(input, id: "e", topic: "format")
        b.dependsOn = ["a"]
        c.dependsOn = ["a", "d"]
        d.dependsOn = ["c"]
        for expired in [false, true] {
            if expired { a.validUntil = "2026-12-31T00:00:00Z" }
            let rows = [d, e, c, b, a]
            input.decisions?.records = rows
            input.decisions?.originals = rows
            input.decisions?.needs = rows.map { .init(topic: $0.topic, product: .TokiGraph, kind: .choice, read: false) }
            let result = try XCTUnwrap(run(input).decisions)
            XCTAssertEqual(result.reused.sorted(), expired ? ["e"] : ["a", "b", "e"])
            XCTAssertEqual(result.invalidated, expired ? ["a", "b", "c", "d"] : ["c", "d"])
        }
    }

    func testExpiredBranchCannotRemindAnEarlierConflict() throws {
        var input = try request()
        var b = decision(input, id: "b"), c = decision(input, id: "c")
        b.value = "speed"
        c.value = "cost"
        c.validUntil = Date(timeIntervalSince1970: 1_800_000_000).ISO8601Format()
        let rows = [decision(input), b, c]
        input.decisions?.records = rows
        input.decisions?.originals = rows
        let before = try BusinessReview.assess(input, at: Date(timeIntervalSince1970: 1_799_999_000))
        let prior = try XCTUnwrap(before.decisions?.open.first?.ticket)
        input.decisions?.presented = [.init(ticket: prior, event: "wake", consumed: false,
            lastActivity: "2026-12-01T00:00:00Z", attempts: 0, limit: 2, quietSeconds: 60)]
        let after = try XCTUnwrap(run(input).decisions)
        XCTAssertTrue(after.invalidated.contains("c"))
        XCTAssertTrue(after.open.isEmpty)
        XCTAssertEqual(after.verify, ["priority"])
    }

    func testPresentedQuestionWaitsAndReminderIsBoundToTheExactEpisode() throws {
        var input = try request()
        let first = try XCTUnwrap(run(input).decisions)
        XCTAssertEqual(first.ask, ["priority"])
        let ticket = try XCTUnwrap(first.open.first?.ticket)
        var notice = BusinessReview.Presentation(ticket: ticket, event: "ev", consumed: false,
            lastActivity: Date(timeIntervalSince1970: 1_799_999_990).ISO8601Format(),
            attempts: 0, limit: 1, quietSeconds: 60)
        input.decisions?.presented = [notice]
        let waiting = try run(input)
        XCTAssertFalse(waiting.complete)
        XCTAssertEqual(waiting.decisions?.ask, [])
        XCTAssertEqual(waiting.decisions?.open.first?.afterSeconds, 50)
        notice.lastActivity = "2026-12-01T00:00:00Z"
        input.decisions?.presented = [notice, notice]
        XCTAssertEqual(try run(input).decisions?.open.count, 1)
        XCTAssertEqual(try run(input).decisions?.open.first?.attempt, 1)
        notice.consumed = true
        input.decisions?.presented?.append(notice)
        XCTAssertThrowsError(try run(input))
        input.decisions?.presented = [notice]
        XCTAssertNil(try run(input).decisions?.open.first?.attempt)
        notice.consumed = false
        notice.attempts = 1
        notice.lastReminder = "2026-12-02T00:00:00Z"
        input.decisions?.presented = [notice]
        XCTAssertNil(try run(input).decisions?.open.first?.attempt)
        input.snapshot = .init(revision: "r2", currentRevision: "r2", policyRef: "rules-v1")
        XCTAssertEqual(try run(input).decisions?.ask, ["priority"])
        input.decisions?.needs = [.init(topic: "ocr", product: .Mochiwaza, kind: .technical, read: false)]
        let technical = try run(input)
        XCTAssertEqual(technical.next, "observe")
        XCTAssertEqual(technical.decisions?.ask, [])
        XCTAssertEqual(technical.decisions?.verify, ["ocr"])
    }

    func testDecisionMetricsAgainstIndependentExpectationsAcrossAllIndustryInputs() throws {
        typealias M = EvalFolioDecisionMetrics
        let url = try XCTUnwrap(Bundle.module.url(forResource: "industry-reviews", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        let variants = ["new", "valid", "expired", "missing", "conflict", "replacement"]
        let plan = M.Plan(cohortRef: "industry", revision: "1", observationSource: "review", truthSource: "fixture",
                          opportunityRefs: cases.flatMap { row in variants.map { row.id + "-" + $0 } })
        var truths = [M.Truth](), observed = [M.Observation](), latest = [M.Observation](), alwaysAsk = [M.Observation]()
        for row in cases {
            for variant in variants {
                var input = try request(row.id)
                let id = row.id + "-" + variant
                var old = decision(input), next = decision(input, id: "d2")
                next.value = "speed"
                if variant == "expired" { old.validUntil = "2026-06-01T00:00:00Z" }
                if variant == "replacement" { next.supersedes = ["d1"] }
                var records = variant == "new" ? [] : [old]
                if variant == "replacement" || variant == "conflict" { records.append(next) }
                input.decisions?.records = records
                input.decisions?.originals = variant == "missing" ? [] : records
                let result = try run(input)
                let report = try XCTUnwrap(result.decisions)
                let eligible = row.complete || row.gate == "reapprove"
                let valid = eligible && ["valid", "replacement"].contains(variant)
                let expected = valid ? M.Choice.decision(variant == "valid" ? "d1" : "d2") : .noReuse
                XCTAssertEqual(report.ask, eligible && ["new", "conflict"].contains(variant) ? ["priority"] : [], id)
                XCTAssertEqual(result.complete, row.complete && valid, id)
                XCTAssertNotEqual(result.gate, "allow")
                XCTAssertEqual(result.gate == "reconcile", row.gate == "reconcile", id)
                let evidence = M.Evidence(cohortRef: "industry", revision: "1", opportunityRef: id,
                                          source: "review", ref: "observation-" + id)
                truths.append(.init(evidence: .init(cohortRef: "industry", revision: "1", opportunityRef: id,
                    source: "fixture", ref: "expected-" + id), expected: expected))
                observed.append(.init(evidence: evidence, asked: !report.ask.isEmpty,
                    applied: report.reused.first.map(M.Choice.decision) ?? .noReuse, intervention: nil))
                latest.append(.init(evidence: evidence, asked: eligible && records.isEmpty,
                    applied: eligible ? records.last.map { .decision($0.id) } ?? .noReuse : .noReuse, intervention: nil))
                alwaysAsk.append(.init(evidence: evidence, asked: eligible, applied: .noReuse, intervention: nil))
            }
        }
        let actual = try M.score(plan, observations: observed, truths: truths)
        XCTAssertEqual(actual.reasked.upper, 0)
        XCTAssertEqual(actual.misapplied.upper, 0)
        XCTAssertEqual(actual.correctReuse.lower, 22)
        XCTAssertEqual(actual.reused.upper, 22)
        XCTAssertEqual(actual.interventionMs.missing, 180)
        XCTAssertNil(actual.interventionMs.lower)
        XCTAssertEqual(try M.score(plan, observations: latest, truths: truths).misapplied.lower, 33)
        XCTAssertEqual(try M.score(plan, observations: alwaysAsk, truths: truths).reasked.lower, 22)
    }
}
