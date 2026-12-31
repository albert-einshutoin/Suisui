import XCTest
import os
@testable import SuisuiCore

@MainActor
final class MeetingWorkflowTests: XCTestCase {
    private func step(_ work: String, after: [String] = []) -> MeetingReview.Step {
        .init(snapshot: MeetingReviewExample.snapshot(workId: work), after: after,
              evidence: MeetingReviewExample.observations(workId: work))
    }

    private func read(_ plan: [MeetingReview.Step], slots: Int = 2) async throws -> [MeetingReview.StepResult] {
        try await MeetingReview().workflow(plan, generation: 1, parallelism: slots,
            currentGeneration: { 1 }, selectedDocument: { work, id in
                guard id == "pdf1", let doc = MeetingReviewExample.snapshot(workId: work).confirmedDocument
                else { throw ProductFailure.denied }
                return doc
            })
    }

    func testForkAndJoinGiveSameOrderedReadsWithOneOrTwoSlots() async throws {
        let plan = [step("a"), step("b"), step("c", after: ["a", "b"])]
        let serial = try await read(plan, slots: 1)
        let parallel = try await read(plan)
        XCTAssertEqual(serial, parallel)
        XCTAssertEqual(parallel.count, 3)
        for item in parallel {
            guard case let .inspected(.reviewed(_, next, _), score) = item else { return XCTFail() }
            XCTAssertEqual(next.intent, "finish")
            XCTAssertEqual(score?.verdict, "pass")
            XCTAssertTrue(item.releasesDependents)
        }
    }

    func testJoinRequiresEveryDeclaredBranchIncludingMissingReports() async throws {
        func branches(_ work: String) -> [MeetingReview.Step] {
            var failed = step(work), unknown = step(work), missing = step(work)
            failed.evidence = MeetingReviewExample.observations(workId: work, attempts: [.init(id: "x", approved: false)])
            unknown.evidence = MeetingReviewExample.observations(workId: work, traceComplete: false)
            missing.evidence = nil
            return [step(work), failed, unknown, missing]
        }
        for (left, a) in branches("a").enumerated() {
            for (right, b) in branches("b").enumerated() {
                let plan = [a, b, step("c", after: ["a", "b"])]
                let serial = try await read(plan, slots: 1)
                let parallel = try await read(plan)
                XCTAssertEqual(parallel, serial)
                XCTAssertEqual(parallel[2].releasesDependents, left == 0 && right == 0)
                if left != 0 || right != 0 { XCTAssertEqual(parallel[2], .blocked) }
            }
        }
    }

    func testRejectsInvalidGraphBeforeOpeningAnyDocument() async throws {
        var other = step("b")
        other.snapshot.context = .init(requestId: "b", scopeRef: "other", workId: "b", revision: "s1")
        let a = step("a")
        let dense = (0..<13).map { i in step("w\(i)", after: (0..<i).map { "w\($0)" }) }
        let cases: [([MeetingReview.Step], Int, ProductFailure)] = [
            ([], 1, .invalid), ([a], 0, .invalid), ([a], 33, .limit), (Array(repeating: a, count: 33), 1, .limit),
            ([a, a], 1, .invalid), ([a, other], 2, .denied), (dense, 1, .limit),
            ([a, step("b", after: ["a", "a"])], 1, .invalid),
            ([a, step("b", after: ["c"]), step("c", after: ["b"])], 1, .invalid),
            ([step("K"), step("b", after: ["K"])], 2, .invalid)
        ]
        for (plan, slots, failure) in cases {
            do {
                _ = try await MeetingReview().workflow(plan, generation: 1, parallelism: slots,
                    currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.unavailable })
                XCTFail("accepted malformed plan")
            } catch { XCTAssertEqual(error as? ProductFailure, failure) }
        }
    }

    func testOnlyVerifiedBranchesReleaseReadsAndPendingStillReconciles() async throws {
        var missing = step("a"), uncertain = step("b"), pending = step("p", after: ["c"])
        missing.evidence = nil
        uncertain.evidence = MeetingReviewExample.observations(workId: "b", traceComplete: false)
        pending.snapshot.reminder.prior = "uncertain"
        let plan = [missing, uncertain, step("c", after: ["a"]), step("d", after: ["b"]),
                    pending, step("e", after: ["p"]), step("f"), step("g", after: ["f", "d"])]
        let results = try await MeetingReview().workflow(plan, generation: 1, parallelism: 2,
            currentGeneration: { 1 }, selectedDocument: { work, _ in
                guard ["a", "b", "f"].contains(work),
                      let doc = MeetingReviewExample.snapshot(workId: work).confirmedDocument
                else { throw ProductFailure.denied }
                return doc
            })
        guard case .inspected(.reviewed, nil) = results[0],
              case let .inspected(.reviewed, score) = results[1],
              case let .inspected(.reconcile(_, "p", "op1"), check) = results[4] else { return XCTFail() }
        XCTAssertEqual(score?.verdict, "unknown")
        XCTAssertEqual(check?.verdict, "unknown")
        XCTAssertTrue(results[6].releasesDependents)
        for i in [2, 3, 5, 7] { XCTAssertEqual(results[i], .blocked) }
    }

    func testResumptionUsesLedgerEvenWhenLoopIsStalled() async throws {
        var a = step("a"), b = step("b"), c = step("c", after: ["a"])
        let loop = try ResumePolicy.assessReentry(history: [("1", "read", false), ("2", "review", false)],
            nextStep: "read", cycle: ["read", "review"], threshold: 1)
        XCTAssertEqual(loop, .stalled)
        a.reentry = loop
        b.reentry = .unknown
        c.reentry = loop
        let live = try ResumePolicy.assessDelivery(deliveryID: "d1", acknowledged: false,
                                                  sessions: [("d1", "session")])
        guard case .running = live else { return XCTFail() }
        c.preflight = .init(scopeRef: "project", workId: "c", revision: "s1", operationRef: "op1",
                            observedAt: c.snapshot.wake.now, complete: true, attempts: [.running],
                            confirmedApproval: nil)
        var old = step("d", after: ["a"])
        old.snapshot.wake.snapshot.operationRef = "op1"
        old.snapshot.reminder.prior = "uncertain"
        old.snapshot.wake.event.kind = "cancel"
        let results = try await MeetingReview().workflow([a, b, c, old], generation: 1, parallelism: 2,
            currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        XCTAssertEqual(results[0], .held(.stalled))
        XCTAssertEqual(results[1], .held(.unknown))
        guard case .inspected(.reconcile(_, "c", "op1"), _) = results[2],
              case let .inspected(.waiting(wake), _) = results[3] else { return XCTFail() }
        XCTAssertEqual(wake.reason, "unresolved")
        XCTAssertEqual(wake.state.operationRef, "op1")
    }

    func testOneAcceptedDeliveryDoesNotSettleAnotherAttempt() async throws {
        var a = step("a")
        let evidence = MeetingReviewExample.observations(workId: "a", attempts: [.init(id: "first", approved: true)],
            receipts: [.init(id: "receipt", attemptId: "first")])
        a.evidence = .init(caseRef: evidence.caseRef, runRef: evidence.runRef, expected: 1,
                           trace: evidence.trace, state: evidence.state)
        let cases: [([ExecutionCheck.Preflight.Attempt], Bool)] = [
            ([.accepted, .running], true), ([.unknown, .accepted], true), ([.accepted], false),
            ([.accepted, .accepted], true)
        ]
        for (attempts, complete) in cases {
            a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
                observedAt: a.snapshot.wake.now, complete: complete, attempts: attempts, confirmedApproval: nil)
            let results = try await read([a, step("b", after: ["a"])])
            XCTAssertEqual(results[0], .unsettledDeliveries(operationRef: "op1"))
            XCTAssertFalse(results[0].releasesDependents)
            XCTAssertEqual(results[1], .blocked)
        }
        a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
            observedAt: a.snapshot.wake.now, complete: true, attempts: [.confirmedAbsent, .accepted],
            confirmedApproval: nil)
        let settled = try await read([a, step("b", after: ["a"])])
        XCTAssertTrue(settled[1].releasesDependents)
    }

    func testFutureBudgetRestrictsTheCurrentExtractorBeforeOpening() async throws {
        var a = step("a")
        a.snapshot.route.remainingCost = 100
        a.snapshot.route.candidates[0].maxCost = 80
        var later = a.snapshot.route
        later.candidates[0].maxCost = 40
        a.requiredLater = [later]
        let plan = [a, step("b", after: ["a"])]
        let results = try await MeetingReview().workflow(plan, generation: 1, parallelism: 2,
            currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        guard case let .inspected(.unroutable(route), _) = results[0] else { return XCTFail() }
        XCTAssertEqual(route.excluded.first?.reason, "cost")
        XCTAssertEqual(results[1], .blocked)
        a.snapshot.route.remainingCost = 39
        let deferred = try await read([a])
        XCTAssertEqual(deferred, [.deferredBudget(.insufficient(0))])
        a.snapshot.route.remainingCost = 120
        let ready = try await read([a])
        XCTAssertTrue(ready[0].releasesDependents)
    }

    func testReceiptCannotReplacePostFixVerificationOrProvenance() async throws {
        typealias Example = MeetingReviewExample
        let b = step("b", after: ["a"])
        let good = Example.proof("r2")
        let ok = try await read([Example.fixed("r2", recorded: good, current: good), b])
        XCTAssertTrue(ok[1].releasesDependents)
        let long = String(repeating: "a", count: 256)
        let large = Example.proof("r2", report: long, reportID: long)
        let boundary = try await read([Example.fixed("r2", recorded: large, current: large,
                                                     reportID: long, scoredVersion: long), b])
        XCTAssertTrue(boundary[1].releasesDependents)
        let changed = try await read([Example.fixed("r3", recorded: good, current: good), b])
        XCTAssertEqual(changed, [.unverified, .blocked])
        let other = Example.proof("r2", work: "b")
        let unrelated = Example.proof("r2", document: "pdf2")
        let rewritten = Example.proof("r2", report: "v2")
        for (recorded, current, error) in [(good, Optional(Example.proof("r3")), ProductFailure.stale),
                                           (good, nil, .uncertain), (other, other, .denied),
                                           (unrelated, unrelated, .stale), (rewritten, rewritten, .stale),
                                           (Example.proof("r1"), Example.proof("r1"), .stale)] {
            do {
                _ = try await read([Example.fixed("r2", recorded: recorded, current: current), b])
                XCTFail("accepted unrelated verification")
            } catch let failure { XCTAssertEqual(failure as? ProductFailure, error) }
        }
    }

    func testRevisionChangeDiscardsWaveAndCancellationStopsBeforeRead() async throws {
        let plan = [step("a"), step("b", after: ["a"])]
        let version = OSAllocatedUnfairLock(initialState: UInt64(1))
        do {
            _ = try await MeetingReview().workflow(plan, generation: 1, parallelism: 2,
                currentGeneration: { version.withLock { $0 } }, selectedDocument: { work, _ in
                    guard work == "a", let doc = MeetingReviewExample.snapshot(workId: work).confirmedDocument
                    else { throw ProductFailure.denied }
                    version.withLock { $0 += 1 }
                    return doc
                })
            XCTFail("published a stale result")
        } catch { XCTAssertEqual(error as? ProductFailure, .stale) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try await MeetingReview().workflow(plan, generation: 1, parallelism: 2,
                currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        }
        do { try await task.value; XCTFail("continued after cancellation") }
        catch { XCTAssertEqual(error as? ProductFailure, .cancelled) }
    }
}
