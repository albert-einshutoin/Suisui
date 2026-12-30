#if canImport(SuisuiCore)
@testable import SuisuiCore
#endif

// Same permitted, synthetic input for the host tests, replacement proof and benchmarks.
enum MeetingReviewExample {
    static let text = "件名:計画\n日付:2026-12-24\n版:3"

    static func snapshot() -> MeetingReview.Snapshot {
        let now = "2026-12-23T06:05:00Z"
        let due = "2026-12-23T06:00:00Z"
        return .init(
            context: .init(requestId: "preview", scopeRef: "project", workId: "req1", revision: "s1"),
            wake: .init(snapshot: .init(state: "waiting", remainingSteps: 3, wakeAt: due),
                        event: .init(id: "w1", kind: "wake", consumed: false), now: now),
            query: .init(pattern: "request_documents", startId: "req1", sourceRevision: "s1",
                         validAt: due, knownAt: now, coverage: "complete", maxDepth: 2, maxEdges: 10, limit: 3,
                         edges: [
                            .init(id: "e1", source: "req1", target: "thread", relation: "thread",
                                  evidenceRef: "m1", visible: true, validFrom: due, knownFrom: due),
                            .init(id: "e2", source: "thread", target: "pdf1", relation: "document",
                                  evidenceRef: "m2", visible: true, validFrom: due, knownFrom: now)
                         ]),
            confirmedDocument: .init(workId: "req1", scopeRef: "project", revision: "s1", documentId: "pdf1",
                                     documentScope: "projectDocs", summary: text),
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

    static let ledger = MeetingReview.AuditEvidence(workId: "req1", scopeRef: "project", revision: "s1",
        input: .init(caseRef: "late", runRef: "run1", operationRef: "op1", traceRef: "trace",
                     stateRef: "receiver", traceComplete: true, stateComplete: true,
                     expected: 0, attempts: [], receipts: []))
}
