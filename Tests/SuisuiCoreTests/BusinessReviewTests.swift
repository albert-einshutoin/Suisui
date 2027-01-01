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
