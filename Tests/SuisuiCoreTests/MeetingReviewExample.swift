#if canImport(SuisuiCore)
@testable import SuisuiCore
#endif

// Same permitted, synthetic input for the host tests, replacement proof and benchmarks.
enum MeetingReviewExample {
    static let text = "件名:計画\n日付:2026-12-24\n版:3"

    static func snapshot(workId: String = "req1") -> MeetingReview.Snapshot {
        let now = "2026-12-23T06:05:00Z"
        let due = "2026-12-23T06:00:00Z"
        return .init(
            context: .init(requestId: workId == "req1" ? "preview" : "preview-" + workId, scopeRef: "project", workId: workId, revision: "s1"),
            wake: .init(snapshot: .init(state: "waiting", remainingSteps: 3, wakeAt: due),
                        event: .init(id: "w1", kind: "wake", consumed: false), now: now),
            query: .init(pattern: "request_documents", startId: workId, sourceRevision: "s1",
                         validAt: due, knownAt: now, coverage: "complete", maxDepth: 2, maxEdges: 10, limit: 3,
                         edges: [
                            .init(id: "e1", source: workId, target: "thread", relation: "thread",
                                  evidenceRef: "m1", visible: true, validFrom: due, knownFrom: due),
                            .init(id: "e2", source: "thread", target: "pdf1", relation: "document",
                                  evidenceRef: "m2", visible: true, validFrom: due, knownFrom: now)
                         ]),
            confirmedDocument: .init(workId: workId, scopeRef: "project", revision: "s1", documentId: "pdf1",
                                     documentScope: "projectDocs", summary: text),
            target: .init(path: .init(targetId: "pdf1", edgeIds: ["e1", "e2"], evidenceRefs: ["m1", "m2"]),
                          title: "計画", date: "2026-12-24", scope: .single(requiredPages: [1])),
            route: .init(task: "extract_meeting", locale: "ja", policyRef: "p1", zone: "local_only", network: false,
                         allowRemote: false, ambiguous: false, remainingMs: 100, remainingCost: 0, minimumBps: 9000,
                         now: now, validUntil: "2026-12-24T00:00:00Z", candidates: [
                            .init(id: "local-extractor", local: true, requiresNetwork: false, allowsLocalData: true,
                                  ready: true, eligible: true, maxCost: 0, expectedCost: 0,
                                  p95Ms: 50, qualityBps: 9500, calibrationRef: "cal1")
                         ]),
            reminder: .init(operationRef: "op1", commandRef: "reminder", policyRef: "p1", factsRef: "f1",
                            now: now, allowed: true, cancelled: false, fulfilled: true, remainingAttempts: 1,
                            prior: "none")
        )
    }

    static let ledger = observations()

    static func observations(workId: String = "req1", stateSource: String = "destination", stateRevision: String = "s1",
                             stateOperation: String = "op1", stateRun: String = "run1",
                             traceComplete: Bool = true,
                             attempts: [RunEvaluation.Attempt] = [],
                             receipts: [RunEvaluation.Receipt] = []) -> MeetingReview.AuditEvidence {
        .init(caseRef: "late", runRef: "run1", expected: 0,
              trace: .init(context: .init(requestId: "a", scopeRef: "project", workId: workId, revision: "s1"),
                           ledgerId: "attempts", reference: "trace", operationRef: "op1",
                           caseRef: "late", runRef: "run1", complete: traceComplete, rows: attempts),
              state: .init(context: .init(requestId: "b", scopeRef: "project", workId: workId, revision: stateRevision),
                           ledgerId: stateSource, reference: "receiver", operationRef: stateOperation,
                           caseRef: "late", runRef: stateRun, complete: true, rows: receipts))
    }

    static func proof(_ version: String, work: String = "a", document: String = "pdf1",
               report: String = "v1", reportID: String = "proof") -> EvidenceQuery.Provenance {
        .init(snapshot: .init(scopeRef: "project", workId: work, revision: "s1",
            sourceRevision: "s1", accessRevision: "grant", startId: work), lineageId: "line",
            inputs: [.init(artifactId: document, versionId: version, producerId: "fix", completedOrder: 2)],
            startedOrder: 3,
            report: .init(artifactId: reportID, versionId: report, producerId: "test", completedOrder: 4))
    }

    static func fixed(_ end: String, recorded: EvidenceQuery.Provenance?, current: EvidenceQuery.Provenance?,
                      reportID: String = "proof", scoredVersion: String = "v1",
                      access: @escaping @Sendable () -> String = { "grant" }) -> MeetingReview.Step {
        var a = MeetingReview.Step(snapshot: snapshot(workId: "a"), after: [], evidence: observations(workId: "a"))
        a.snapshot.target?.artifactVersion = "r2"
        let request = EvalFolioVerification.Request(schema: "evalfolio/verification/1", scopeRef: "project",
            required: [.init(branchRef: "unit", lineageRef: "line", fixRef: "fix", checkRef: "test",
                             revision: "r2", currentRevision: "r2", completed: 2)],
            checks: [.init(scopeRef: "project", branchRef: "unit", lineageRef: "line", fixRef: "fix",
                checkRef: "test", evidenceRef: reportID, startRevision: "r2", endRevision: end,
                started: 3, finished: 4, unchanged: true, independent: true, verdict: .pass)])
        @Sendable func graph(_ access: String) -> EvidenceQuery.Snapshot {
            .init(scopeRef: "project", workId: "a", revision: "s1", sourceRevision: "s1",
                  accessRevision: access, startId: "a")
        }
        a.verification = .init(request: request, scoredVersions: [reportID: scoredVersion],
                               recorded: recorded.map { ["unit": $0] } ?? [:],
                               current: current.map { ["unit": $0] } ?? [:],
                               graph: graph("grant"), currentGraph: { graph(access()) })
        return a
    }
}
