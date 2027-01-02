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

    func testOnlyTheApprovedMeetingSkillCanReadTheSelectedDocument() throws {
        let snapshot = MeetingReviewExample.snapshot()
        let doc = try XCTUnwrap(snapshot.confirmedDocument)
        var host = MeetingReview()
        host.meetingGrants = [:]
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .denied) }
        host.meetingGrants = [.meeting: .init(providerID: "local-extractor",
            providerVersion: MeetingExtraction.schema, fields: ["title"])]
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .denied) }
        host.meetingGrants = [.meeting: .init(providerID: "local-extractor",
            providerVersion: "old", fields: MeetingExtraction.ReviewSkill.meeting.fields)]
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .stale) }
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

    func testIndependentBranchesMayFinishInEitherOrderButCannotSkipARead() async throws {
        let plan = [step("start"), step("a", after: ["start"]), step("b", after: ["start"]),
                    step("finish", after: ["a", "b"])]
        let outcomes = try await read(plan)
        let procedure = try NextAction.Replan.Procedure(revision: "s1", entry: "start", goal: "finish", steps: plan.map {
            .init(ref: $0.snapshot.context.workId, version: $0.snapshot.context.revision,
                  action: .observe, durationMs: 1, after: $0.after)
        })
        let released = zip(plan, outcomes).compactMap { step, result in
            result.releasesDependents ? step.snapshot.context.workId : nil
        }
        XCTAssertEqual(released.count, 4)
        XCTAssertTrue(try procedure.acceptsCompletionOrder(released))
        XCTAssertTrue(try procedure.acceptsCompletionOrder(["start", "b", "a", "finish"]))
        XCTAssertFalse(try procedure.acceptsCompletionOrder(["start", "a", "finish"]))
        XCTAssertFalse(try procedure.acceptsCompletionOrder(["start", "finish", "b", "a"]))
    }

    func testImpactRequiresFreshRoutingBeforeReadingTheDocument() async throws {
        var a = step("a")
        a.routing = .init(currentPolicyRef: "p1", importance: .init(minimumBps: 9000, maxCost: 0),
                          impact: .init(minimumBps: 9501, maxCost: 0), explicitRemoteConsent: false)
        let held = try await MeetingReview().workflow([a], generation: 1, parallelism: 1,
            currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        guard case .inspected(.unroutable, _) = held.first else { return XCTFail() }
        a.routing = .init(currentPolicyRef: "p2", importance: .init(minimumBps: 9000, maxCost: 0),
                          impact: .init(minimumBps: 9500, maxCost: 0), explicitRemoteConsent: false)
        do { _ = try await read([a]); XCTFail("stale policy") }
        catch { XCTAssertEqual(error as? ProductFailure, .stale) }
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

    private func acceptedStep() -> MeetingReview.Step {
        var a = step("a")
        let evidence = MeetingReviewExample.observations(workId: "a", attempts: [.init(id: "first", approved: true)],
            receipts: [.init(id: "receipt", attemptId: "first")])
        a.evidence = .init(caseRef: evidence.caseRef, runRef: evidence.runRef, expected: 1,
                           trace: evidence.trace, state: evidence.state)
        return a
    }

    func testOneAcceptedDeliveryDoesNotSettleAnotherAttempt() async throws {
        var a = acceptedStep()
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

    func testDiagnosisRequiresVisibleIndependentSourceAndExistingEpisode() throws {
        let snapshot = step("a").snapshot
        var query = snapshot.query
        var crosscheck = query.edges[1]
        crosscheck.id = "e3"
        crosscheck.target = "report"
        crosscheck.evidenceRef = "m3"
        query.edges.append(crosscheck)
        let graph = EvidenceQuery.Snapshot(scopeRef: "project", workId: "a", revision: "s1",
                                          sourceRevision: "s1", accessRevision: "grant", startId: "a")
        let event = EvidenceQuery.Occurrence(causeId: "unit", versionId: "r2", occurrenceId: "episode")
        let cause = ResumePolicy.Cause(scopeRef: "project", causeID: "unit", episodeID: "episode")
        func diagnose(_ ref: String, owner: String = "a", complete: Bool = true, access: String = "grant",
                      purpose: SenseLintReviewCore.LearningPurpose = .diagnosis) throws -> SenseLintReviewCore.Learning {
            let review = SenseLintReviewCore(scopeRef: "project", workId: "a", sourceRevision: "s1",
                complete: true, entries: [
                    ("row1", "episode", "failure_observation", "unit", "m2", .verified, [], []),
                    ("row2", "episode", "independent_check", "unit", ref, .verified, [], [])
                ])
            return try MeetingReview.diagnose(context: snapshot.context, query: query, graph: graph,
                events: ["e2": event, "e3": event, "e4": event], event: event, owners: [(cause, owner)],
                ownerSnapshot: .init(scopeRef: "project", workId: "a", revision: "s1", sourceRevision: "s1",
                                     accessRevision: access, startId: "a"), indexComplete: complete,
                review: review, purpose: purpose, current: { graph })
        }
        XCTAssertEqual(try diagnose("m2"), .hypothesis)
        XCTAssertEqual(try diagnose("m3"), .knownIssue(evidenceRefs: ["m2", "m3"]))
        XCTAssertEqual(try diagnose("m3", purpose: .ruleChange), .ruleChangeRequiresApproval)
        XCTAssertThrowsError(try diagnose("m3", owner: "b")) { XCTAssertEqual($0 as? ProductFailure, .denied) }
        XCTAssertThrowsError(try diagnose("m3", complete: false)) { XCTAssertEqual($0 as? ProductFailure, .uncertain) }
        XCTAssertThrowsError(try diagnose("m3", access: "old")) { XCTAssertEqual($0 as? ProductFailure, .denied) }
        var unreviewed = crosscheck
        unreviewed.id = "e4"
        unreviewed.target = "objection"
        unreviewed.evidenceRef = "m4"
        query.edges.append(unreviewed)
        XCTAssertEqual(try diagnose("m3"), .hypothesis)
        query.edges.removeLast()
        query.edges.removeLast()
        XCTAssertThrowsError(try diagnose("m3")) { XCTAssertEqual($0 as? ProductFailure, .denied) }
    }

    func testARecurrenceOrMissingHistoryOverridesAReportPass() async throws {
        let proof = MeetingReviewExample.proof("r2")
        var a = MeetingReviewExample.fixed("r2", recorded: proof, current: proof)
        let before = EvalFolioVerification.Finding(scopeRef: "project", causeRef: "unit",
            evidenceRef: "before", revision: "r1", lineageRef: "line", observed: 1)
        let after = EvalFolioVerification.Finding(scopeRef: "project", causeRef: "unit",
            evidenceRef: "after", revision: "r2", lineageRef: "line", observed: 5)
        a.verification?.causes = .init(baseline: "r1", target: "r2", findings: [before], complete: true)
        a.snapshot.target?.artifactVersion = "r3"
        let stale = try await read([a])
        XCTAssertEqual(stale, [.unverified])
        a.snapshot.target?.artifactVersion = "r2"
        for (rows, complete, improved) in [([before, before], true, true), ([before], false, false),
                                           ([before, after], true, false), ([], true, false)] {
            a.verification?.causes = .init(baseline: "r1", target: "r2", findings: rows, complete: complete)
            let result = try await read([a, step("b", after: ["a"])])
            XCTAssertEqual(result[1].releasesDependents, improved)
            if !improved { XCTAssertEqual(result, [.unverified, .blocked]) }
        }
    }

    func testRoundCarriesMissingEditionAndSeparatesAFailedCheckFromAnUnseenOne() throws {
        var a = step("a").snapshot
        let selection = MeetingReview.Selection(workId: "a", scopeRef: "project", revision: "s1",
            documentId: "pdf1", documentScope: "projectDocs", summary: "件名:計画\n日付:2026-12-24")
        a.confirmedDocument = selection
        let fields = ["title", "meetingDate", "revision"]
        let plan = NextAction.Replan(scopeRef: "project", workId: "a", revision: "s1", snapshotRef: "capture",
            targetRef: "pdf1", unresolved: nil, requiredRefs: fields, evidence: fields.map {
                .init(ref: $0, parents: 0, recorded: "s1", current: "s1", validFrom: 1, expiresAt: 9)
            }, complete: true, authorized: true)
        let host = MeetingReview()
        let first = try host.reviewRound(a, selectedDocument: { _ in selection }, plan: plan, observations: [
            .init(ref: "title", version: "s1", outcome: .passed),
            .init(ref: "meetingDate", version: "s1", outcome: .failed)
        ], after: nil, now: 1, limit: 3)
        XCTAssertEqual(first.handoff?.needs.items.map(\.field), ["revision"])
        XCTAssertEqual(first.handoff?.owner, .missing)
        guard case .reviewed(let round) = first.plan else { return XCTFail() }
        XCTAssertEqual(round.remaining, ["revision"])
        XCTAssertEqual(round.verified.last?.outcome, .failed)
        let retry = try host.reviewRound(a, selectedDocument: { _ in selection }, plan: plan,
                                         observations: [], after: round, now: 2, limit: 3)
        guard case .reviewed(let stopped) = retry.plan else { return XCTFail() }
        XCTAssertEqual(stopped.status, .stalled)
        let held = try host.reviewRound(a, selectedDocument: { _ in throw ProductFailure.denied },
            plan: plan, observations: [], after: stopped, now: 3, limit: 3)
        XCTAssertEqual(held.plan, .hold)
        XCTAssertNil(held.handoff)
        XCTAssertThrowsError(try host.reviewRound(a, selectedDocument: { _ in selection }, plan: plan,
            observations: [.init(ref: "revision", version: "s1", outcome: .passed)],
            after: round, now: 2, limit: 3)) { XCTAssertEqual($0 as? ProductFailure, .uncertain) }

        let text = "担当:@alice\n" + selection.summary
        let assigned = MeetingReview.Selection(workId: "a", scopeRef: "project", revision: "s1",
            documentId: "pdf1", documentScope: "projectDocs", summary: text)
        a.confirmedDocument = assigned
        let proof = MeetingExtraction.OwnerAssignment(context: a.context,
            input: .init(sourceRef: "pdf1", pageBudget: 1, pages: [.init(page: 1, text: text)]),
            personID: "alice", evidence: .init(page: 1, scalars: 3..<9))
        let quoted = try host.reviewRound(a, selectedDocument: { _ in assigned }, plan: plan,
            observations: [], after: nil, now: 1, limit: 3, source: .quotation)
        XCTAssertEqual(quoted.handoff?.owner, .unverified)
        let confirmed = try host.reviewRound(a, selectedDocument: { _ in assigned }, plan: plan,
            observations: [], after: nil, now: 1, limit: 3, source: .assignment, assignment: proof)
        XCTAssertEqual(confirmed.handoff?.owner, .confirmed("alice"))
    }

    func testEditionMismatchProvidesReviewSpanButStillStopsNormalPreview() throws {
        var a = step("a").snapshot
        a.target?.requiredRevision = "4"
        let doc = try XCTUnwrap(a.confirmedDocument)
        let fields = ["title", "meetingDate", "revision"]
        let plan = NextAction.Replan(scopeRef: "project", workId: "a", revision: "s1", snapshotRef: "capture",
            targetRef: "pdf1", unresolved: nil, requiredRefs: fields, evidence: fields.map {
                .init(ref: $0, parents: 0, recorded: "s1", current: "s1", validFrom: 1, expiresAt: 9)
            }, complete: true, authorized: true)
        let host = MeetingReview()
        let review = try host.reviewRound(a, selectedDocument: { _ in doc }, plan: plan,
            observations: [.init(ref: "title", version: "s1", outcome: .passed)], after: nil, now: 1, limit: 2)
        let issue = try XCTUnwrap(review.handoff?.needs.items.first)
        XCTAssertEqual(issue.reason, .editionMismatch)
        XCTAssertEqual(issue.evidence.first?.page, 1)
        XCTAssertThrowsError(try host.preview(a) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .stale) }
    }

    func testPriorReviewNeedsAnUnchangedVisiblePathAndAnActiveOriginal() async throws {
        let now = "2026-12-23T06:05:00Z"
        let earlier = "2026-12-23T06:00:00Z"
        func reviewed(_ basis: SenseLintReviewCore.Snapshot.Row.Basis, withdrawn: String? = nil,
                      grant: String = "g1") -> MeetingReview.Step {
            var a = step("a")
            a.snapshot.query.edges[1].knownFrom = earlier
            let authority = EvidenceQuery.Snapshot(scopeRef: "project", workId: "a", revision: "s1",
                sourceRevision: "s1", accessRevision: "g1", startId: "a")
            let fact = FactValidation.Fact(id: "record", subject: "a", relation: "meeting_document",
                target: "pdf1", targetType: "document", certainty: "confirmed", evidenceRef: "m2")
            let review = SenseLintReviewCore(scopeRef: "project", workId: "a", sourceRevision: "s1",
                complete: true, entries: [("record", "a", "meeting_document", "pdf1", "m2", .verified, [], [])])
            a.reuse = .init(validAt: earlier, knownAt: earlier, path: a.snapshot.target!.path,
                            graph: authority, currentGraph: {
                .init(scopeRef: "project", workId: "a", revision: "s1",
                      sourceRevision: "s1", accessRevision: grant, startId: "a")
            }, review: review, source: .init(context: a.snapshot.context, namespace: "meetings",
                vocabularyRevision: "v1", sourceRevision: "s1", subject: "a", subjectType: "request",
                rows: [.init(fact: fact, basis: basis, observedAt: earlier,
                             validFrom: earlier, validUntil: "2026-12-24T00:00:00Z")],
                sources: [.init(id: "m2", kind: .original, parent: nil, withdrawnAt: withdrawn)]))
            return a
        }
        let ok = try await read([reviewed(.checkedOriginal)])
        XCTAssertTrue(ok[0].releasesDependents)
        var newPath = reviewed(.checkedOriginal)
        newPath.snapshot.query.edges[1].knownFrom = now
        var later = reviewed(.checkedOriginal)
        later.snapshot.query.validAt = now
        later.snapshot.query.edges[1].validFrom = now
        var replaced = reviewed(.checkedOriginal)
        let original = try XCTUnwrap(replaced.snapshot.target)
        var replacement = original.path
        replacement.edgeIds[0] = "replacement"
        replaced.snapshot.target = .init(path: replacement, title: original.title, date: original.date,
                                         scope: original.scope)
        replaced.snapshot.query.edges[0].id = "replacement"
        for a in [newPath, later, replaced, reviewed(.ai), reviewed(.extraction),
                  reviewed(.checkedOriginal, withdrawn: now)] {
            let result = try await MeetingReview().workflow([a, step("b", after: ["a"])], generation: 1,
                parallelism: 2, currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
            XCTAssertEqual(result, [.unverified, .blocked])
        }
        do { _ = try await read([reviewed(.checkedOriginal, grant: "g2")]); XCTFail("revoked grant") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
    }

    func testFailedReadOnlyPostponesOriginalLookupWithinBothBudgets() async throws {
        var a = step("a")
        a.snapshot.reminder.prior = "uncertain"
        a.snapshot.confirmedDocument = nil
        a.snapshot.target = nil
        let context = a.snapshot.context
        func failure(_ attempts: Int, operation: String = "op1", context: ProductContext) -> MeetingReview.FailedRead {
            .init(context: context, operationRef: operation, failedReads: attempts, attemptLimit: 3,
                  initialSeconds: 4, capSeconds: 16, minimumSeconds: 3, remainingSeconds: 10, sample: 0)
        }
        a.snapshot.failedRead = failure(1, context: context)
        let delayed = try await read([a, step("b", after: ["a"])])
        guard case .inspected(.recheck("project", "a", "op1", 3), _) = delayed[0] else { return XCTFail() }
        XCTAssertEqual(delayed[1], .blocked)
        a.snapshot.wake.snapshot.remainingSteps = 1
        let final = try await read([a])
        XCTAssertEqual(final[0], delayed[0])
        a.snapshot.wake.snapshot.remainingSteps = 0
        let exhausted = try await read([a])
        guard case .inspected(.waiting(let stopped), _) = exhausted[0] else { return XCTFail() }
        XCTAssertEqual(stopped.state.operationRef, "op1")
        XCTAssertEqual(stopped.reason, "exhausted")
        a.snapshot.wake.snapshot.remainingSteps = 3
        a.snapshot.failedRead = failure(3, context: context)
        let held = try await read([a])
        guard case .inspected(.recheck("project", "a", "op1", nil), _) = held[0] else { return XCTFail() }
        a.snapshot.failedRead = failure(1, operation: "unrelated", context: context)
        do { _ = try await read([a]); XCTFail("wrong operation") }
        catch { XCTAssertEqual(error as? ProductFailure, .stale) }
        a.snapshot.failedRead = failure(1, context: step("another").snapshot.context)
        do { _ = try await read([a]); XCTFail("wrong work") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
        a.snapshot.wake.event.kind = "cancel"
        let cancelled = try await read([a])
        guard case .inspected(.waiting(let wake), _) = cancelled[0] else { return XCTFail() }
        XCTAssertEqual(wake.state.operationRef, "op1")
    }

    func testFinalCommandInspectionIsBoundToTheOriginalApprovalAndNeverReleasesARead() async throws {
        var a = step("a")
        a.snapshot.target?.requiredRevision = "3"
        a.snapshot.reminder.fulfilled = false
        let expiry = "2026-12-24T00:00:00Z"
        let approval = ExecutionCheck.Approval(operationRef: "op1", commandRef: "reminder",
            policyRef: "p1", factsRef: "f1", expiresAt: expiry)
        a.snapshot.reminder.approval = approval
        let now = a.snapshot.wake.now
        a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
                            observedAt: now, complete: true, attempts: [], confirmedApproval: approval)
        let key = ExecutionCheck.EffectKey(scopeRef: "project", workId: "a", causeRef: "cause",
                                          effectRef: "reminder", targetRef: "pdf1", targetRevision: "3")
        a.effect = .init(key: key, history: .init(key: key, revision: "s1", observedAt: now,
            policyRef: "p1", authorized: true, complete: true, entries: []))
        func command(_ byte: UInt8) -> ExecutionCheck.Command {
            .init(effect: key, principalRef: "user", endpointRef: "mock", arguments: Data([byte]))
        }
        let grant = ExecutionCheck.Capability(grantRef: "grant", expiresAt: expiry, approval: approval, command: command(1))
        let claim = ExecutionCheck.Reservation(requestId: a.snapshot.context.requestId, revision: "s1",
            attemptRef: "attempt", expiresAt: expiry, capability: grant)
        func impact(_ person: String) -> ExecutionCheck.Impact {
            .init(scopeRef: "project", workId: "a", operationRef: "op1", reversible: false, affectedRefs: [person])
        }
        let execution = ExecutionCheck.DecisionEvidence.executionApproval(record: approval, approved: impact("a"), current: impact("a"))
        func stage(_ allowed: Bool, endpoint: String = "mock") -> ExecutionCheck.StagePolicy {
            .init(scopeRef: "project", workId: "a", revision: "s1", observedAt: now, policyRef: "p1",
                  stageRef: "reminder", principalRef: "user", endpointRef: endpoint, allowed: allowed, writes: false)
        }
        for evidence in [ExecutionCheck.DecisionEvidence.read, .handled, .reviewed, .decided, .completed,
                         .executionApproval(record: approval, approved: impact("a"), current: impact("b"))] {
            a.effect?.inspection = .init(command: command(1), capability: grant, policy: stage(true), checkpoint: .dryRun, evidence: evidence)
            let blocked = try await read([a])
            guard case let .inspected(.reviewed(_, _, gate), _) = blocked[0] else { return XCTFail() }
            XCTAssertEqual(gate.decision, "reapprove")
        }
        a.effect?.inspection = .init(command: command(1), capability: grant, policy: stage(true), checkpoint: .dryRun, evidence: .executed)
        let unknown = try await read([a])
        guard case .inspected(.reconcile, _) = unknown.first else { return XCTFail() }
        a.effect?.inspection = .init(command: command(1), capability: grant, policy: stage(true), checkpoint: .dryRun, evidence: execution)
        a.effect?.inspection?.policy = stage(false)
        let denied = try await read([a])
        guard case .checkedReminder(.stopped(let stop), _) = denied[0] else { return XCTFail() }
        XCTAssertEqual(stop.decision, "deny")
        a.effect?.inspection?.policy = stage(true, endpoint: "other")
        do { _ = try await read([a]); XCTFail("foreign endpoint") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
        a.effect?.inspection?.policy = stage(true)
        let preview = try await read([a])
        guard case .checkedReminder(.wouldAllow, _) = preview[0] else { return XCTFail() }
        a.effect?.inspection = .init(command: command(1), capability: grant, policy: stage(true),
            checkpoint: .reserved(attemptRef: "attempt", claims: [claim], complete: true), evidence: execution)
        let checked = try await read([a, step("b", after: ["a"])])
        guard case .checkedReminder(.matched, _) = checked[0] else { return XCTFail() }
        XCTAssertEqual(checked[1], .blocked)
        a.effect?.inspection = .init(command: command(2), capability: grant, policy: stage(true), checkpoint: .dryRun, evidence: execution)
        do { _ = try await read([a]); XCTFail("changed arguments") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
        a.effect?.inspection = .init(command: command(1), capability: grant, policy: stage(true),
            checkpoint: .reserved(attemptRef: "attempt", claims: [claim, claim], complete: true), evidence: execution)
        do { _ = try await read([a]); XCTFail("competing claim") }
        catch { XCTAssertEqual(error as? ProductFailure, .uncertain) }
        a.snapshot.reminder.prior = "uncertain"
        let pending = try await read([a])
        guard case .inspected(.reconcile, _) = pending[0] else { return XCTFail() }
    }

    func testRetryAcrossOperationIDsHoldsBeforeOpeningAndKeepsPriorID() async throws {
        var a = step("a")
        a.snapshot.target?.requiredRevision = "3"
        a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
            observedAt: a.snapshot.wake.now, complete: true, attempts: [], confirmedApproval: nil)
        let key = ExecutionCheck.EffectKey(scopeRef: "project", workId: "a", causeRef: "cause",
                                          effectRef: "reminder", targetRef: "pdf1", targetRevision: "3")
        a.effect = .init(key: key, history: .init(key: key, revision: "s1", observedAt: a.snapshot.wake.now,
            policyRef: "p1", authorized: true, complete: true, entries: [
                .init(key: key, operationRef: "old", attemptRef: "attempt", state: .unknown)
            ]))
        let results = try await MeetingReview().workflow([a, step("b", after: ["a"])], generation: 1,
            parallelism: 2, currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        XCTAssertEqual(results, [.reviewPriorEffects(["old"]), .blocked])
        a.effect = .init(key: key, history: .init(key: key, revision: "s1", observedAt: a.snapshot.wake.now,
            policyRef: "p1", authorized: true, complete: true, entries: []))
        a.snapshot.target?.requiredRevision = "4"
        do { _ = try await read([a]); XCTFail("history for another edition") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
        a.preflight = nil
        do { _ = try await read([a]); XCTFail("missing current ledger") }
        catch { XCTAssertEqual(error as? ProductFailure, .invalid) }
    }

    func testEarlierEditionStillNeedsReconciliationWhileCurrentReceiptStaysIndependent() async throws {
        var a = acceptedStep()
        a.snapshot.target?.requiredRevision = "3"
        a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
            observedAt: a.snapshot.wake.now, complete: true, attempts: [.accepted], confirmedApproval: nil)
        func key(_ edition: String) -> ExecutionCheck.EffectKey {
            .init(scopeRef: "project", workId: "a", causeRef: "cause", effectRef: "reminder",
                  targetRef: "pdf1", targetRevision: edition)
        }
        func effect(_ rows: [ExecutionCheck.EffectHistory.Entry]) -> MeetingReview.Effect {
            .init(key: key("3"), history: .init(key: key("3"), revision: "s1", observedAt: a.snapshot.wake.now,
                policyRef: "p1", authorized: true, complete: true, entries: rows))
        }
        a.effect = effect([])
        let received = try await read([a])
        XCTAssertTrue(received[0].releasesDependents)
        a.effect = effect([.init(key: key("3"), operationRef: "op1", attemptRef: "same", state: .accepted)])
        do { _ = try await read([a]); XCTFail("current operation repeated in the search ledger") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
        a.effect = effect([.init(key: key("2"), operationRef: "old", attemptRef: "other", state: .running)])
        let changed = try await read([a])
        XCTAssertEqual(changed, [.reviewPriorEffects(["old"])])
        a.snapshot.confirmedDocument = nil
        a.snapshot.target = nil
        let removed = try await read([a])
        a.effect = effect([])
        a.evidence = nil
        for attempts: [ExecutionCheck.Preflight.Attempt] in [[.unknown], [.running], [.accepted, .unknown]] {
            a.preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
                observedAt: a.snapshot.wake.now, complete: true, attempts: attempts, confirmedApproval: nil)
            let pending = try await read([a])
            if attempts.count == 1 {
                XCTAssertEqual(pending, [.inspected(.reconcile(scopeRef: "project", workId: "a", operationRef: "op1"), nil)])
            } else {
                XCTAssertEqual(pending, [.unsettledDeliveries(operationRef: "op1")])
            }
        }
        XCTAssertEqual(removed, changed)
    }

    func testMandatoryReviewKeepsItsTimeSlotAndDoesNotDelayReconciliation() async throws {
        var a = step("a")
        var later = a.snapshot.route
        later.remainingMs = 60
        a.requiredLater = [later]
        a.serialRemainingMs = 109
        let results = try await MeetingReview().workflow([a], generation: 1, parallelism: 1,
            currentGeneration: { 1 }, selectedDocument: { _, _ in throw ProductFailure.denied })
        guard case let .inspected(.unroutable(route), _) = results[0] else { return XCTFail() }
        XCTAssertEqual(route.excluded.first?.reason, "latency")
        a.serialRemainingMs = 110
        let ready = try await read([a])
        XCTAssertTrue(ready[0].releasesDependents)
        a.serialRemainingMs = 0
        a.snapshot.reminder.prior = "uncertain"
        let pending = try await read([a])
        guard case .inspected(.reconcile(_, "a", "op1"), _) = pending[0] else { return XCTFail() }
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
        let checked = OSAllocatedUnfairLock(initialState: false)
        let revoked = Example.fixed("r2", recorded: good, current: good, access: {
            checked.withLock { seen in
                defer { seen = true }
                return seen ? "revoked" : "grant"
            }
        })
        do { _ = try await read([revoked, b]); XCTFail("released after access changed") }
        catch { XCTAssertEqual(error as? ProductFailure, .denied) }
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
