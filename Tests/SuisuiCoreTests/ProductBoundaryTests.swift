import XCTest
@testable import SuisuiCore

final class ProductBoundaryTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private struct Example<P: ProductKernel>: Codable {
        var name: String
        var input: P.Input
        var output: P.Output?
        var error: ProductFailure?
    }

    func testHostAndSerializedPortsMeetAllProductCases() throws {
        func verify<P: ProductKernel & Sendable>(_ product: P.Type) throws {
            let slug = try XCTUnwrap(P.schema.split(separator: "/").first)
            let data = try Data(contentsOf: root.appendingPathComponent("contracts/\(slug)/v1/cases.json"))
            let cases = try ProductWire.decode([Example<P>].self, from: data)
            XCTAssertFalse(cases.isEmpty)
            let wire = ProductPort<P> { try ProductWire.respond(P.self, to: $0) }
            for example in cases {
                let context = ProductContext(requestId: example.name, scopeRef: "scope", workId: "work", revision: "v1")
                XCTAssertNotEqual(example.output == nil, example.error == nil)
                for port in [ProductPort<P>(), wire] {
                    if let code = example.error {
                        XCTAssertThrowsError(try port.call(example.input, context: context), example.name) {
                            XCTAssertEqual($0 as? ProductFailure, code, example.name)
                        }
                    } else {
                        XCTAssertEqual(try port.call(example.input, context: context), example.output, example.name)
                    }
                }
            }
        }
        try verify(RunEvaluation.self)
        try verify(RoutePolicy.self)
        try verify(ExecutionCheck.self)
        try verify(ResumePolicy.self)
        try verify(NextAction.self)
        try verify(FactValidation.self)
        try verify(EvidenceQuery.self)
        try verify(MeetingExtraction.self)
    }

    func testProductDependenciesOnlyPointToSharedWireOrFoundation() throws {
        let directory = root.appendingPathComponent("Sources/SuisuiCore/Products")
        let mapping = ["evaluation": "RunEvaluation", "model-router": "RoutePolicy", "harness": "ExecutionCheck",
                       "loop": "ResumePolicy", "orchestrator": "NextAction", "ontology": "FactValidation",
                       "graph": "EvidenceQuery", "agents": "MeetingExtraction"]
        let manager = FileManager.default
        XCTAssertEqual(Set(try manager.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix(".") }),
                       Set(mapping.keys).union(["ProductWire.swift"]))
        func check(_ file: URL, owner: String?) throws {
            XCTAssertFalse(try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
            let source = try String(contentsOf: file, encoding: .utf8)
            for line in source.split(separator: "\n") where line.contains("import ") {
                XCTAssertEqual(line, "import Foundation", file.path)
            }
            for name in mapping.values where name != owner {
                XCTAssertFalse(source.contains(name), "\(file.lastPathComponent) references \(name)")
            }
            for forbidden in ["Suisui", "SQLite", "URLSession", "FileManager", "Process(", "UserDefaults"] {
                XCTAssertFalse(source.contains(forbidden), "\(file.lastPathComponent) references \(forbidden)")
            }
        }
        try check(directory.appendingPathComponent("ProductWire.swift"), owner: nil)
        for (slug, name) in mapping {
            let dir = directory.appendingPathComponent(slug)
            XCTAssertFalse(try dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
            let files = try manager.contentsOfDirectory(atPath: dir.path).filter { !$0.hasPrefix(".") }
            XCTAssertEqual(files.sorted(), ["\(name).swift", "\(name)Contract.swift"])
            for file in files { try check(dir.appendingPathComponent(file), owner: name) }
        }
    }

    func testHostRejectsForeignStaleAndMalformedResultsWithoutRetry() throws {
        let snapshot = MeetingReviewExample.snapshot()
        for (key, code): (String, ProductFailure) in [
            ("requestId", .denied), ("scopeRef", .denied), ("workId", .denied), ("expectedRevision", .stale),
            ("schema", .unsupported), ("extra", .invalid), ("error", .invalid)
        ] {
            let port = ProductPort<ResumePolicy> { data in
                let reply = try ProductWire.respond(ResumePolicy.self, to: data)
                var body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
                if key == "error" { body[key] = ["code": "invalid", "reason": "invalid"] }
                else { body[key] = "other" }
                return try JSONSerialization.data(withJSONObject: body)
            }
            XCTAssertThrowsError(try port.call(snapshot.wake, context: snapshot.context)) {
                XCTAssertEqual($0 as? ProductFailure, code)
            }
        }
        let unavailable = ProductPort<ResumePolicy> { _ in throw ProductFailure.unavailable }
        XCTAssertThrowsError(try unavailable.call(snapshot.wake, context: snapshot.context)) {
            XCTAssertEqual($0 as? ProductFailure, .unavailable)
        }
    }

    func testExchangeRejectsNonASCIIContextAndCrossSubjectFacts() throws {
        let context = ProductContext(requestId: "K", scopeRef: "project", workId: "req1", revision: "s1")
        let loop = ProductPort<ResumePolicy> { data in
            // The Kelvin sign is equivalent to K under Swift String equality, but isn't a v1 ID.
            let reply = try ProductWire.respond(ResumePolicy.self, to: data)
            var body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
            body["requestId"] = "\u{212A}"
            return try JSONSerialization.data(withJSONObject: body)
        }
        XCTAssertThrowsError(try loop.call(MeetingReviewExample.snapshot().wake, context: context)) {
            XCTAssertEqual($0 as? ProductFailure, .invalid)
        }
        let ontology = ProductPort<FactValidation> { _ in
            XCTFail("foreign facts must not reach the adapter")
            throw ProductFailure.unavailable
        }
        let fact = FactValidation.Fact(id: "f1", subject: "other", relation: "meeting_document",
            target: "pdf", targetType: "document", certainty: "confirmed", evidenceRef: "e1")
        XCTAssertThrowsError(try ontology.call(.init(packRef: "meetings/v1", subject: context.workId,
            coverage: "complete", facts: [fact]), context: context)) {
            XCTAssertEqual($0 as? ProductFailure, .denied)
        }
    }

    func testAuditRequiresEvidenceFromSameScopeWorkAndRevision() throws {
        var host = MeetingReview()
        host.evaluation = .init(location: .local) { data in
            XCTFail("mismatched evidence must not reach the evaluator")
            return try ProductWire.respond(RunEvaluation.self, to: data)
        }
        var snapshot = MeetingReviewExample.snapshot()
        var otherOperation = MeetingReviewExample.ledger
        otherOperation.input.operationRef = "other"
        XCTAssertThrowsError(try host.audit(otherOperation, for: snapshot)) {
            XCTAssertEqual($0 as? ProductFailure, .denied)
        }
        for (scope, work, revision, error) in [
            ("other", "req1", "s1", ProductFailure.denied),
            ("project", "other", "s1", .denied),
            ("project", "req1", "s2", .stale)
        ] {
            snapshot.context = .init(requestId: "audit", scopeRef: scope, workId: work, revision: revision)
            XCTAssertThrowsError(try host.audit(MeetingReviewExample.ledger, for: snapshot)) {
                XCTAssertEqual($0 as? ProductFailure, error)
            }
        }
    }

    func testPageBudgetIsEnforcedBeforeSendingText() throws {
        let port = ProductPort<MeetingExtraction> { _ in
            XCTFail("no document text may leave the port on invalid page selection")
            throw ProductFailure.unavailable
        }
        let page = MeetingExtraction.Page(page: 1, text: "Title: One")
        let other = MeetingExtraction.Page(page: 2, text: "Title: Two")
        for (budget, second, error) in [(1, other, ProductFailure.limit), (2, page, .invalid)] {
            XCTAssertThrowsError(try port.call(.init(sourceRef: "pdf1", pageBudget: budget, pages: [page, second]),
                                               context: MeetingReviewExample.snapshot().context)) {
                XCTAssertEqual($0 as? ProductFailure, error)
            }
        }
    }

    func testReceiptDoesNotResolveConflictingExtractedFacts() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let doc = try XCTUnwrap(snapshot.confirmedDocument)
        let conflicting = MeetingReview.Selection(workId: doc.workId, scopeRef: doc.scopeRef,
            revision: doc.revision, documentId: doc.documentId, documentScope: doc.documentScope,
            summary: doc.summary + "\n日付:2026-12-25")
        snapshot.confirmedDocument = conflicting
        guard case let .reviewed(content, plan, check) = try MeetingReview().preview(snapshot, selectedDocument: { _ in conflicting }) else {
            return XCTFail("expected preview")
        }
        XCTAssertEqual(content.status, "partial")
        XCTAssertEqual(plan.intent, "ask")
        XCTAssertEqual(check.decision, "deny")
        XCTAssertEqual(check.reason, "fulfilled")
    }

    func testPreviewHonorsSelectionAndSeparatesReceiptFromExtraction() throws {
        let doc = ScopedAutomationDocument(id: "pdf1", title: "Meeting", scope: .projectDocs,
                                           redactedSummary: MeetingReviewExample.text, inclusionReason: "selected")
        var request = DocumentScopedAutomationRequest(id: "req1", userRequest: "review", documents: [doc],
                                                      contextStrategy: .localFTS, proposedOutputs: [])
        var snapshot = MeetingReviewExample.snapshot()
        var host = MeetingReview()
        host.evaluation = .init(location: .local) { _ in throw ProductFailure.unavailable }
        guard case let .reviewed(content, plan, decision) = try request.previewMeeting(snapshot, scopeRef: "project", revision: "s1", using: host) else {
            return XCTFail("expected preview")
        }
        XCTAssertEqual(content.status, "complete")
        XCTAssertEqual(plan.intent, "finish")
        XCTAssertEqual(decision.reason, "fulfilled")
        XCTAssertThrowsError(try host.audit(MeetingReviewExample.ledger, for: snapshot))
        snapshot.reminder.fulfilled = false
        guard case let .reviewed(_, next, check) = try request.previewMeeting(snapshot, scopeRef: "project", revision: "s1", using: host) else {
            return XCTFail("expected preview")
        }
        XCTAssertEqual(next.intent, "propose")
        XCTAssertEqual(check.decision, "reapprove")
        snapshot.reminder.prior = "uncertain"
        XCTAssertEqual(try request.previewMeeting(snapshot, scopeRef: "project", revision: "s1", using: host),
                       .reconcile(scopeRef: "project", workId: "req1", operationRef: "op1"))
        snapshot.reminder.prior = "none"
        XCTAssertThrowsError(try request.previewMeeting(snapshot, scopeRef: "other", revision: "s1", using: host))
        XCTAssertThrowsError(try request.previewMeeting(snapshot, scopeRef: "project", revision: "s2", using: host))
        request.documents[0].redactedSummary += "changed"
        XCTAssertThrowsError(try request.previewMeeting(snapshot, scopeRef: "project", revision: "s1", using: host)) {
            XCTAssertEqual($0 as? ProductFailure, .stale)
        }
        for documents in [[], [doc, doc]] {
            request.documents = documents
            XCTAssertThrowsError(try request.previewMeeting(snapshot, scopeRef: "project", revision: "s1", using: host))
        }
    }

    func testEvidenceComparisonUsesOneVisibleSnapshotAndIndependentBudgets() throws {
        var sample = MeetingReviewExample.snapshot()
        let earlier = sample.query.validAt
        var hidden = sample.query.edges[1]
        hidden.id = "hidden"
        hidden.visible = false
        sample.query.edges.append(hidden)
        var swapped = MeetingReview()
        swapped.graph = .init(location: .local) { data in
            let request = try ProductWire.decode(ProductWire.Request<EvidenceQuery.Input>.self, from: data)
            XCTAssertEqual(request.input.edges.map(\.id), ["e1", "e2"])
            return try ProductWire.respond(EvidenceQuery.self, to: data)
        }
        for budget in [1, 2] {
            sample.query.maxEdges = budget
            var past = sample.query
            past.knownAt = earlier
            let port = ProductPort<EvidenceQuery>()
            for host in [MeetingReview(), swapped] {
                let pair = try host.compareEvidence(in: sample, knownAt: earlier) { edges in
                    XCTAssertEqual(edges.map(\.id), ["e1", "e2"])
                    return sample.context
                }
                XCTAssertEqual(pair.current, try port.call(sample.query, context: sample.context))
                XCTAssertEqual(pair.previous, try port.call(past, context: sample.context))
            }
        }
    }

    func testEvidenceComparisonRejectsRevocationStaleScopeAndAdapterFailure() throws {
        let sample = MeetingReviewExample.snapshot()
        let earlier = sample.query.validAt
        var host = MeetingReview()
        host.graph = .init(location: .local) { try ProductWire.respond(EvidenceQuery.self, to: $0) }
        for (review, revokeAt) in [(MeetingReview(), 2), (host, 2), (host, 3)] {
            var checks = 0
            XCTAssertThrowsError(try review.compareEvidence(in: sample, knownAt: earlier) { _ in
                checks += 1
                if checks == revokeAt { throw ProductFailure.denied }
                return sample.context
            }) { XCTAssertEqual($0 as? ProductFailure, .denied) }
            XCTAssertEqual(checks, revokeAt)
        }
        host.graph = .init(location: .local) { data in
            let request = try ProductWire.decode(ProductWire.Request<EvidenceQuery.Input>.self, from: data)
            if request.input.knownAt == earlier { throw ProductFailure.unavailable }
            return try ProductWire.respond(EvidenceQuery.self, to: data)
        }
        XCTAssertThrowsError(try host.compareEvidence(in: sample, knownAt: earlier) { _ in sample.context }) {
            XCTAssertEqual($0 as? ProductFailure, .unavailable)
        }
        host.graph = .init(location: .local) { _ in XCTFail("unexpected disclosure"); throw ProductFailure.invalid }
        for (scope, revision, expected) in [("other", "s1", ProductFailure.denied), ("project", "s2", .stale)] {
            XCTAssertThrowsError(try host.compareEvidence(in: sample, knownAt: earlier) { _ in
                .init(requestId: "fresh", scopeRef: scope, workId: "req1", revision: revision)
            }) { XCTAssertEqual($0 as? ProductFailure, expected) }
        }
        for time in ["2026-02-30T01:00:00Z", "2026-12-24T00:00:00Z"] {
            XCTAssertThrowsError(try host.compareEvidence(in: sample, knownAt: time) { _ in sample.context })
        }
        var blocked = sample
        blocked.reminder.prior = "uncertain"
        XCTAssertThrowsError(try host.compareEvidence(in: blocked, knownAt: earlier) { _ in sample.context })
        var duplicate = sample
        duplicate.query.edges[0].id = "e2"
        var reversed = sample
        reversed.query.edges[1].knownTo = earlier
        for invalid in [duplicate, reversed] {
            XCTAssertThrowsError(try host.compareEvidence(in: invalid, knownAt: earlier) { _ in
                XCTFail("invalid snapshot reached authorization")
                return sample.context
            }) { XCTAssertEqual($0 as? ProductFailure, .invalid) }
            XCTAssertThrowsError(try host.preview(invalid) { _ in throw ProductFailure.invalid })
        }
        host.graph = .init { _ in XCTFail("untrusted adapter"); throw ProductFailure.invalid }
        XCTAssertThrowsError(try host.compareEvidence(in: sample, knownAt: earlier) { _ in sample.context })
    }

    func testReplayAndImpactIndexCannotReopenAnOldDecision() throws {
        let snapshot = MeetingReviewExample.snapshot()
        let wire = ProductPort<ResumePolicy>(location: .local) { try ProductWire.respond(ResumePolicy.self, to: $0) }
        let first = try wire.call(snapshot.wake, context: snapshot.context)
        let next = try ResumePolicy.verifyRecordedStep(snapshot.wake, after: snapshot.wake.snapshot,
                                                       recorded: .success(first))
        XCTAssertEqual(next.remainingSteps, snapshot.wake.snapshot.remainingSteps - 1)
        XCTAssertThrowsError(try ResumePolicy.verifyRecordedStep(snapshot.wake, after: next, recorded: .success(first))) {
            XCTAssertEqual($0 as? ProductFailure, .stale)
        }

        // Only the graph and its dependent resolution need rechecking. The ledger is independent.
        var index = NextAction.ImpactIndex()
        try index.replace(generation: 1, parents: [0, 1, 0])
        XCTAssertEqual(try index.affected(generation: 1, changed: 1), 3)
        XCTAssertThrowsError(try index.replace(generation: 2, parents: [0, 2, 0]))
        XCTAssertThrowsError(try index.affected(generation: 1, changed: 1)) {
            XCTAssertEqual($0 as? ProductFailure, .stale)
        }
    }

    func testHiddenEdgesDoNotChangeVisibleResultsOrConsumeBudget() throws {
        let sample = MeetingReviewExample.snapshot()
        let selected = try XCTUnwrap(sample.confirmedDocument)
        var host = MeetingReview()
        host.graph = .init(location: .local) { data in
            let request = try ProductWire.decode(ProductWire.Request<EvidenceQuery.Input>.self, from: data)
            XCTAssertTrue(request.input.edges.allSatisfy(\.visible))
            return try ProductWire.respond(EvidenceQuery.self, to: data)
        }
        for coverage in ["complete", "unknown", "partial"] {
            for budget in [1, 2, 3] {
                var snapshot = sample
                snapshot.query.coverage = coverage
                snapshot.query.maxEdges = budget
                let expected = try host.preview(snapshot) { _ in selected }
                let graph = ProductPort<EvidenceQuery>()
                let visible = try graph.call(snapshot.query, context: snapshot.context)
                for var edge in sample.query.edges {
                    edge.visible = false
                    edge.id = "0" + edge.id
                    snapshot.query.edges.append(edge)
                }
                XCTAssertEqual(try graph.call(snapshot.query, context: snapshot.context), visible)
                XCTAssertEqual(try host.preview(snapshot) { _ in selected }, expected)
            }
        }
        var revoked = sample
        revoked.query.edges[1].visible = false
        var absent = revoked
        absent.query.edges.removeLast()
        XCTAssertEqual(try host.preview(revoked) { _ in selected }, try host.preview(absent) { _ in selected })
        let old = EvidenceQuery.Output(sourceRevision: "s1", coverage: "unknown", bindings: [], reason: "restricted")
        host.graph = substitute(EvidenceQuery.self, old)
        XCTAssertThrowsError(try host.graph.call(absent.query, context: absent.context)) {
            XCTAssertEqual($0 as? ProductFailure, .denied)
        }
        XCTAssertThrowsError(try host.preview(revoked) { _ in selected })
    }

    func testGraphReplacementCannotClaimCompletenessBeyondBudgetOrOmitPaths() throws {
        var snapshot = MeetingReviewExample.snapshot()
        var host = MeetingReview()
        var answer = try host.graph.call(snapshot.query, context: snapshot.context)
        XCTAssertEqual(answer.coverage, "complete")
        for budget in [1, 2] {
            snapshot.query.maxEdges = budget
            if budget == 2 { answer.bindings.removeAll() }
            host.graph = substitute(EvidenceQuery.self, answer)
            XCTAssertThrowsError(try host.preview(snapshot) { _ in
                XCTFail("An inconsistent answer must not open the document")
                return try XCTUnwrap(snapshot.confirmedDocument)
            }) { XCTAssertEqual($0 as? ProductFailure, .denied) }
        }
    }

    func testVisibilityProjectionRejectsInvalidEdgesBeforeHandoff() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let doc = try XCTUnwrap(snapshot.confirmedDocument)
        var host = MeetingReview()
        host.graph = .init(location: .local) { _ in XCTFail("invalid snapshot"); throw ProductFailure.denied }
        var hidden = snapshot.query.edges[0]
        hidden.visible = false
        snapshot.query.edges.append(hidden)
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .invalid) }
        snapshot.query.edges[2].id = "hidden"
        snapshot.query.edges[2].validTo = hidden.validFrom
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .invalid) }
        snapshot.query.edges[2].validTo = nil
        snapshot.query.edges[2].knownTo = hidden.knownFrom
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .invalid) }
        hidden.source = String(repeating: "a", count: 256)
        hidden.target = String(repeating: "b", count: 256)
        hidden.evidenceRef = String(repeating: "c", count: 256)
        for i in 0..<1000 {
            hidden.id = "h-\(i)" + String(repeating: "x", count: 200)
            snapshot.query.edges.append(hidden)
        }
        snapshot.query.edges[2].knownTo = nil
        XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .limit) }
        for i in snapshot.query.edges.indices { snapshot.query.edges[i].visible = true }
        for review in [host, MeetingReview()] {
            XCTAssertThrowsError(try review.compareEvidence(in: snapshot, knownAt: snapshot.query.validAt) { _ in
                XCTFail("oversized snapshot reached authorization")
                return snapshot.context
            }) { XCTAssertEqual($0 as? ProductFailure, .limit) }
        }
    }

    func testReconciliationRejectsMismatchedOperation() throws {
        var snapshot = MeetingReviewExample.snapshot()
        snapshot.reminder.prior = "started"
        snapshot.wake.snapshot.operationRef = "another"
        XCTAssertThrowsError(try MeetingReview().preview(snapshot) { _ in throw ProductFailure.invalid }) {
            XCTAssertEqual($0 as? ProductFailure, .denied)
        }
    }

    func testConfirmedAbsenceRequiresFreshApproval() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let doc = try XCTUnwrap(snapshot.confirmedDocument)
        snapshot.wake.snapshot.operationRef = "op1"
        snapshot.wake.event.kind = "confirmed_absent"
        snapshot.wake.event.operationRef = "op1"
        snapshot.reminder.fulfilled = false
        snapshot.reminder.approval = .init(operationRef: "op1", commandRef: "reminder", policyRef: "p1",
                                           factsRef: "f1", expiresAt: "2026-12-24T00:00:00Z")
        let host = MeetingReview()
        for prior in ["none", "not_started"] {
            snapshot.reminder.prior = prior
            XCTAssertThrowsError(try host.preview(snapshot) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .stale) }
        }
        var resumed = snapshot
        resumed.wake = MeetingReviewExample.snapshot().wake
        XCTAssertThrowsError(try host.preview(resumed) { _ in doc }) { XCTAssertEqual($0 as? ProductFailure, .stale) }
        snapshot.reminder.approval = nil
        guard case let .reviewed(_, _, preflight) = try host.preview(snapshot, selectedDocument: { _ in doc }) else {
            return XCTFail()
        }
        XCTAssertEqual(preflight.decision, "reapprove")
    }

    func testOnlyOneReconciliationKeyWithoutDocumentAccessOrRetry() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let host = MeetingReview()
        func preview() throws -> MeetingReview.Outcome {
            try host.preview(snapshot) { _ in
                XCTFail("pending operations must not reopen the document")
                throw ProductFailure.denied
            }
        }
        let key = MeetingReview.Outcome.reconcile(scopeRef: "project", workId: "req1", operationRef: "op1")
        snapshot.reminder.prior = "started"
        snapshot.confirmedDocument = nil
        XCTAssertEqual(try preview(), key)
        snapshot.wake.event.kind = "cancel"
        guard case let .waiting(held) = try preview() else { return XCTFail() }
        XCTAssertEqual(held.state.operationRef, "op1")
        snapshot.wake.event.kind = "wake"
        snapshot.wake.snapshot.operationRef = "op1"
        snapshot.wake.snapshot.state = "awaiting_result"
        snapshot.wake.event.id = "other-wake"
        snapshot.reminder.prior = "uncertain"
        XCTAssertEqual(try preview(), key)
        var swapped = host
        swapped.loop = substitute(ResumePolicy.self, .init(state: snapshot.wake.snapshot,
                                                         request: "none", reason: "waiting"))
        XCTAssertThrowsError(try swapped.preview(snapshot) { _ in throw ProductFailure.invalid }) {
            XCTAssertEqual($0 as? ProductFailure, .denied)
        }
        snapshot.wake.snapshot.remainingSteps = 0
        guard case let .waiting(paused) = try preview() else { return XCTFail() }
        XCTAssertEqual(paused.state.operationRef, "op1")
        XCTAssertEqual(paused.state.state, "paused")
        snapshot.wake.snapshot.remainingSteps = 3
        snapshot.wake.event.kind = "accepted"
        snapshot.wake.event.operationRef = "op1"
        XCTAssertThrowsError(try preview()) { XCTAssertEqual($0 as? ProductFailure, .stale) }
        snapshot.reminder.prior = "accepted"
        guard case let .waiting(accepted) = try preview() else { return XCTFail() }
        XCTAssertNil(accepted.state.operationRef)
        snapshot.wake.event.kind = "wake"
        snapshot.wake.event.operationRef = nil
        XCTAssertThrowsError(try preview())
        snapshot.reminder.prior = "uncertain"
        snapshot.wake.event.kind = "cancel"
        guard case let .waiting(cancelled) = try preview() else { return XCTFail() }
        XCTAssertEqual(cancelled.state.operationRef, "op1")
        XCTAssertEqual(cancelled.request, "none")
        snapshot.wake.event.kind = "wake"
        snapshot.wake.event.consumed = true
        guard case let .waiting(duplicate) = try preview() else { return XCTFail() }
        XCTAssertEqual(duplicate.state, snapshot.wake.snapshot)
    }

    func testStaleOrForeignSelectionCannotConfirmFactsOrOpenDocument() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let doc = try XCTUnwrap(snapshot.confirmedDocument)
        var host = MeetingReview()
        host.ontology = .init(location: .local) { data in
            XCTFail("A selection outside this work, scope or revision must not confirm a fact")
            return try ProductWire.respond(FactValidation.self, to: data)
        }
        for (work, scope, revision, error) in [
            ("other", doc.scopeRef, doc.revision, ProductFailure.denied),
            (doc.workId, "other", doc.revision, .denied),
            (doc.workId, doc.scopeRef, "old", .stale)
        ] {
            snapshot.confirmedDocument = .init(workId: work, scopeRef: scope, revision: revision,
                documentId: doc.documentId, documentScope: doc.documentScope, summary: doc.summary)
            XCTAssertThrowsError(try host.preview(snapshot) { _ in
                XCTFail("stale selection must not open the document")
                return doc
            }) { XCTAssertEqual($0 as? ProductFailure, error) }
        }
        snapshot.reminder.prior = "uncertain"
        XCTAssertEqual(try host.preview(snapshot) { _ in throw ProductFailure.denied },
                       .reconcile(scopeRef: doc.scopeRef, workId: doc.workId, operationRef: "op1"))
    }

    func testNoTextLeavesHostBeforeConfirmationAndRouting() throws {
        let host = MeetingReview()
        let unreadable: (String) throws -> MeetingReview.Selection = { _ in
            XCTFail("premature document access")
            throw ProductFailure.denied
        }
        var snapshot = MeetingReviewExample.snapshot()
        snapshot.query.edges[1].visible = false
        guard case .unresolved = try host.preview(snapshot, selectedDocument: unreadable) else { return XCTFail() }
        snapshot.query.edges[1].visible = true
        snapshot.query.knownAt = "2026-12-23T06:00:00Z"
        XCTAssertThrowsError(try host.preview(snapshot, selectedDocument: unreadable))
        snapshot.query.knownAt = snapshot.wake.now
        snapshot.route.candidates[0].local = false
        guard case .unroutable = try host.preview(snapshot, selectedDocument: unreadable) else { return XCTFail() }
        snapshot.wake.event.kind = "cancel"
        guard case .waiting = try host.preview(snapshot, selectedDocument: unreadable) else { return XCTFail() }
    }

    // A separate, data-only adapter. It never calls the production decision implementation.
    private func substitute<P: ProductKernel>(_ product: P.Type, _ output: P.Output) -> ProductPort<P> {
        ProductPort(location: .local) { data in
            let request = try ProductWire.decode(ProductWire.Request<P.Input>.self, from: data)
            return try ProductWire.encode(ProductWire.Response(
                schema: request.schema, requestId: request.requestId, scopeRef: request.scopeRef,
                workId: request.workId, expectedRevision: request.revision, output: output, error: nil))
        }
    }

    func testReplacementsRejectWellFormedButContradictoryAnswers() throws {
        let context = MeetingReviewExample.snapshot().context
        func reject<P: ProductKernel>(_ product: P.Type, _ name: String,
                                      change: (inout P.Output) -> Void) throws {
            let slug = try XCTUnwrap(P.schema.split(separator: "/").first)
            let data = try Data(contentsOf: root.appendingPathComponent("contracts/\(slug)/v1/cases.json"))
            let cases = try ProductWire.decode([Example<P>].self, from: data)
            let example = try XCTUnwrap(cases.first { $0.name == name })
            var output = try XCTUnwrap(example.output)
            change(&output)
            try output.validate()
            XCTAssertNotEqual(output, example.output)
            XCTAssertThrowsError(try substitute(product, output).call(example.input, context: context), P.schema)
        }
        try reject(NextAction.self, "proposal") { $0.intent = "stop"; $0.reason = "unavailable" }
        try reject(ExecutionCheck.self, "approved") { $0.decision = "deny"; $0.reason = "prohibited" }
        try reject(ResumePolicy.self, "resume") { $0.reason = "early" }
        try reject(FactValidation.self, "confirmed") { $0.reason = "unconfirmed" }
        try reject(MeetingExtraction.self, "jp") {
            for i in $0.fields.indices {
                switch $0.fields[i].field {
                case "title": $0.fields[i].field = "revision"
                case "revision": $0.fields[i].field = "title"
                default: break
                }
            }
        }
        try reject(RoutePolicy.self, "cheapest") {
            $0.decision = "abstain"
            $0.reason = "no_eligible_route"
            $0.selectedId = nil
            $0.calibrationRef = nil
        }
        try reject(RunEvaluation.self, "once") { $0.evidenceRefs = ["invented"] }
    }

    func testBothAdaptersRejectOversizeAndPreserveTransportFailure() throws {
        let snapshot = MeetingReviewExample.snapshot()
        let pages = (1...17).map { MeetingExtraction.Page(page: $0, text: String(repeating: "x", count: 65536)) }
        let exchange = ProductPort<MeetingExtraction> { _ in XCTFail("over budget"); return Data() }
        for port in [ProductPort<MeetingExtraction>(), exchange] {
            XCTAssertThrowsError(try port.call(.init(sourceRef: "pdf1", pageBudget: 17, pages: pages),
                                               context: snapshot.context)) {
                XCTAssertEqual($0 as? ProductFailure, .limit)
            }
        }
        let limit = ProductPort<ResumePolicy> { _ in Data(#"{"transportError":"limit"}"#.utf8) }
        XCTAssertThrowsError(try limit.call(snapshot.wake, context: snapshot.context)) {
            XCTAssertEqual($0 as? ProductFailure, .limit)
        }
    }

    func testSubstitutionsCannotDiscloseTextOrInventAuthority() throws {
        var snapshot = MeetingReviewExample.snapshot()
        let noRead: (String) throws -> MeetingReview.Selection = { _ in
            XCTFail("unexpected access")
            throw ProductFailure.denied
        }
        let host = MeetingReview()
        var swapped = host
        swapped.agents = .init { _ in XCTFail("not local"); return Data() }
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))
        swapped = host
        swapped.graph = substitute(EvidenceQuery.self, try host.graph.call(snapshot.query, context: snapshot.context))
        snapshot.query.edges[1].visible = false
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))
        snapshot.query.edges[1].visible = true
        snapshot.query.edges[1].knownFrom = "2026-12-24T00:00:00Z"
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))
        snapshot = MeetingReviewExample.snapshot()
        swapped = host
        swapped.router = substitute(RoutePolicy.self, try host.router.call(snapshot.route, context: snapshot.context))
        snapshot.route.remainingMs = 0
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))
        swapped = host
        swapped.loop = substitute(ResumePolicy.self, try host.loop.call(snapshot.wake, context: snapshot.context))
        snapshot.wake.snapshot.remainingSteps = 0
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))

        snapshot = MeetingReviewExample.snapshot()
        let selection = try XCTUnwrap(snapshot.confirmedDocument)
        swapped = host
        swapped.agents = substitute(MeetingExtraction.self, .init(status: "complete", sourceRef: "pdf1",
                                                                  fields: [], gaps: []))
        XCTAssertThrowsError(try swapped.preview(snapshot) { _ in selection })
        swapped = host
        snapshot.reminder.fulfilled = false
        swapped.harness = substitute(ExecutionCheck.self, .init(decision: "allow", reason: "approved", operationRef: "op1"))
        XCTAssertThrowsError(try swapped.preview(snapshot) { _ in selection })
        swapped = host
        swapped.orchestrator = substitute(NextAction.self, .init(intent: "finish", reason: "confirmed",
                                                                 targetRef: "pdf1", evidenceRefs: ["m2"]))
        XCTAssertThrowsError(try swapped.preview(snapshot) { _ in selection })
        swapped = host
        swapped.ontology = substitute(FactValidation.self, .init(status: "valid", reason: "confirmed",
            typedFactIds: ["path-0"], candidates: ["pdf1"], evidenceRefs: ["invented"]))
        XCTAssertThrowsError(try swapped.preview(snapshot, selectedDocument: noRead))
        swapped = host
        swapped.evaluation = substitute(RunEvaluation.self, .init(verdict: "pass", violations: [], accepted: 0,
                                                                  evidenceRefs: [], missing: []))
        var evidence = MeetingReviewExample.ledger
        evidence.input.traceComplete = false
        XCTAssertThrowsError(try swapped.audit(evidence, for: snapshot))
        XCTAssertEqual(try swapped.audit(MeetingReviewExample.ledger, for: snapshot).verdict, "pass")
    }
}
