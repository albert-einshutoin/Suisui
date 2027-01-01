import Foundation

// Development-only process adapter for the locally built CLI packages.
private func installed<P: ProductKernel>(_ product: P.Type, under root: URL) -> ProductPort<P> {
    let slug = String(P.schema.prefix { $0 != "/" })
    let executable = root.appendingPathComponent("\(slug)/.build/release/\(slug)")
    return ProductPort(location: .local) { request in
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // A partial response must not hang the entire exchange test.
        let timeout = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        defer {
            timeout.cancel()
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        try input.fileHandleForWriting.write(contentsOf: request)
        try input.fileHandleForWriting.close()
        var response = Data()
        while let part = try output.fileHandleForReading.read(upToCount: 65536), !part.isEmpty {
            try ProductWire.bound(response.count + part.count <= ProductWire.maxBytes + 1)
            response.append(part)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, response.last == 10 else { throw ProductFailure.unavailable }
        response.removeLast()
        try ProductWire.require(!response.contains(10))
        print("called \(slug)")
        return response
    }
}

private struct Review: Equatable {
    let outcome: MeetingReview.Outcome
    let score: RunEvaluation.Output
}

private func run(_ host: MeetingReview, _ snapshot: MeetingReview.Snapshot) throws -> Review {
    let result = try host.preview(snapshot) { id in
        guard id == "pdf1", let selected = snapshot.confirmedDocument else { throw ProductFailure.denied }
        return selected
    }
    return Review(outcome: result, score: try host.audit(MeetingReviewExample.ledger, for: snapshot))
}

private func adapters(_ directory: URL) -> [(inout MeetingReview) -> Void] {
    [
        { $0.loop = installed(ResumePolicy.self, under: directory) },
        { $0.graph = installed(EvidenceQuery.self, under: directory) },
        { $0.ontology = installed(FactValidation.self, under: directory) },
        { $0.router = installed(RoutePolicy.self, under: directory) },
        { $0.agents = installed(MeetingExtraction.self, under: directory) },
        { $0.orchestrator = installed(NextAction.self, under: directory) },
        { $0.harness = installed(ExecutionCheck.self, under: directory) },
        { $0.evaluation = installed(RunEvaluation.self, under: directory) }
    ]
}

private func swaps(_ directory: URL) throws {
    var snapshot = MeetingReviewExample.snapshot()
    // The closed exchange may shorten opaque strings. The separately installed
    // router still receives the originals, including repeated, ineligible IDs.
    let escaped = String(repeating: "\\\"", count: 127)
    snapshot.route.candidates[0].calibrationRef = escaped + "ok"
    for index in 1..<64 {
        var candidate = snapshot.route.candidates[0]
        candidate.id = escaped + String(index % 60)
        candidate.local = false
        snapshot.route.candidates.append(candidate)
    }
    let local = try RoutePolicy.checkedLocalExchange(snapshot.route, context: snapshot.context)
    try ProductWire.require(local == MeetingReview().router.call(snapshot.route, context: snapshot.context))
    try ProductWire.require(local.calibrationRef == escaped + "ok" && local.excluded.count == 60)
    try ProductWire.require(local.excluded.filter { $0.reason == "duplicate_id" }.count == 3)
    let choices = try RoutePolicy.tradeoffs(for: snapshot.route, decision: local)
    try ProductWire.require(choices.map(\.id) == ["local-extractor"] && choices[0].dominatedBy == nil)
    let expected = try run(MeetingReview(), snapshot)
    guard case let .reviewed(fields, plan, gate) = expected.outcome, fields.status == "complete",
          plan.intent == "finish", gate.decision == "deny", gate.reason == "fulfilled",
          expected.score.verdict == "pass" else { throw ProductFailure.invalid }
    let replacements = adapters(directory)
    var combined = MeetingReview()
    for replace in replacements {
        var single = MeetingReview()
        replace(&single)
        try ProductWire.require(run(single, snapshot) == expected)
        replace(&combined)
    }
    try ProductWire.require(run(combined, snapshot) == expected)
    print("matched \(replacements.count) individual replacements and the combined replacement")

    // Day-only OCR fragments have no month, year or unique meeting binding.
    guard let doc = snapshot.confirmedDocument else { throw ProductFailure.invalid }
    var partial = snapshot
    partial.confirmedDocument = .init(workId: doc.workId, scopeRef: doc.scopeRef,
        revision: doc.revision, documentId: doc.documentId, documentScope: doc.documentScope,
        summary: "件名:計画\n1\n日\n12\n日\n31\n日\n版:1")
    guard case let .reviewed(fragments, next, check) = try run(MeetingReview(), partial).outcome,
          !fragments.fields.contains(where: { $0.field == "meetingDate" }),
          next.intent == "ask", check.decision == "deny" else { throw ProductFailure.invalid }
    print("matched escaped routing IDs and withheld unbound days")

    let earlier = snapshot.query.validAt
    let reference = try MeetingReview().compareEvidence(in: snapshot, knownAt: earlier) { _ in snapshot.context }
    let observed = try combined.compareEvidence(in: snapshot, knownAt: earlier) { _ in snapshot.context }
    try ProductWire.require(reference == observed && observed.current.bindings.count == 1
                            && observed.previous.bindings.isEmpty)
    var pending = snapshot
    pending.reminder.prior = "uncertain"
    let decision = try combined.preview(pending) { _ in throw ProductFailure.denied }
    try ProductWire.require(decision == .reconcile(scopeRef: "project", workId: "req1", operationRef: "op1"))
    let unsettled = try combined.audit(MeetingReviewExample.ledger, for: pending)
    try ProductWire.require(unsettled.verdict == "unknown" && unsettled.missing == ["state"])
    let committed = MeetingReviewExample.observations(attempts: [.init(id: "a1", approved: true)],
        receipts: [.init(id: "one", attemptId: "a1"), .init(id: "two", attemptId: "a1")])
    let violation = try combined.audit(committed, for: pending)
    try ProductWire.require(violation.verdict == "fail" && violation.violations.contains("duplicate"))
    var changed = snapshot
    changed.query.edges[1].evidenceRef = "unreviewed"
    guard case .unresolved = try combined.preview(changed, selectedDocument: { _ in throw ProductFailure.denied })
    else { throw ProductFailure.invalid }
    var mixed = snapshot
    mixed.target?.scope = .mixed
    guard case .unresolved = try combined.preview(mixed, selectedDocument: { _ in throw ProductFailure.denied })
    else { throw ProductFailure.invalid }
    try replan(combined, context: snapshot.context)
    try recovery(combined, snapshot)
    print("matched historical evidence and pending operation reconciliation")
}

// The host supplies the durable firing ID. The second transport delivery is
// distinct but must neither spend another step nor create a second request.
private func recovery(_ host: MeetingReview, _ snapshot: MeetingReview.Snapshot) throws {
    let context = snapshot.context
    var input = snapshot.wake
    var replay = ResumePolicy.Replay()
    var records = [ResumePolicy.Replay.Record]()
    for delivery in ["w1", "retry"] {
        input.event.id = delivery
        input.event.consumed = delivery == "retry"
        let output = try host.loop.call(input, context: context)
        let request = ProductWire.Request(schema: ResumePolicy.schema, requestId: context.requestId,
            scopeRef: context.scopeRef, workId: context.workId, revision: context.revision, input: input)
        let reply = ProductWire.Response(schema: request.schema, requestId: context.requestId,
            scopeRef: context.scopeRef, workId: context.workId, expectedRevision: context.revision,
            output: output, error: nil)
        let record: ResumePolicy.Replay.Record = try (ProductWire.encode(request), ProductWire.encode(reply), "timer")
        try replay.append(request: record.request, response: record.response, occurrenceID: record.occurrenceID)
        records.append(record)
        input.snapshot = output.state
    }
    try replay.verifyCheckpoint(scopeRef: context.scopeRef, workId: context.workId,
        snapshot: ProductWire.encode(input.snapshot), consumed: ["timer"], pending: ["w1/observe"], delivered: [])
    // Restoring a prefix loses the second delivery, even though both cuts have the same state.
    let conflict = try ResumePolicy.Replay.firstConflict(records, [records[0]], delivered: [], retained: [])
    try ProductWire.require(conflict == 1)

    var header = snapshot.query
    var edges = header.edges
    var other = edges[1]
    other.id = "e3"
    other.target = "pdf2"
    other.evidenceRef = "m3"
    edges.append(other)
    header.edges = []
    header.limit = 1
    func authority(_ access: String) -> EvidenceQuery.Snapshot {
        // In the meeting workflow, the authorized root is the request itself.
        // Taking it from the query would silently authorize a misrouted header.
        .init(scopeRef: context.scopeRef, workId: context.workId, revision: context.revision,
              sourceRevision: context.revision, accessRevision: access, startId: context.workId)
    }
    func collect(revoke: Bool) throws -> [EvidenceQuery.Binding] {
        var current = authority("allowed")
        return try EvidenceQuery.collect(header, visibleEdges: edges, maxPages: 2, maxVisits: 4,
                                         snapshot: current, currentSnapshot: { current }) {
            let page = try host.graph.call($0, context: context)
            if revoke { current = authority("revoked") }
            return page
        }
    }
    let paths = try collect(revoke: false)
    try ProductWire.require(paths.map(\.targetId) == ["pdf1", "pdf2"])
    var otherWork = header
    otherWork.startId = "other"
    do {
        _ = try EvidenceQuery.collect(otherWork, visibleEdges: edges, maxPages: 2, maxVisits: 4,
            snapshot: authority("allowed"), currentSnapshot: { authority("allowed") }) { _ in
            throw ProductFailure.invalid
        }
        throw ProductFailure.invalid
    } catch ProductFailure.denied {}
    do {
        _ = try collect(revoke: true)
        throw ProductFailure.invalid
    } catch ProductFailure.denied {}
    // A verified path alone cannot override a withdrawal recorded by the host.
    let fact = FactValidation.Fact(id: "path-0", subject: context.workId, relation: "meeting_document",
        target: paths[0].targetId, targetType: "document", certainty: "confirmed", evidenceRef: "m2")
    let request = FactValidation.Input(packRef: "meetings/v1", subject: context.workId, coverage: "complete", facts: [fact])
    let output = try host.ontology.call(request, context: context)
    let review = SenseLintReviewCore(scopeRef: context.scopeRef, workId: context.workId,
        sourceRevision: context.revision, complete: true,
        entries: [(fact.id, fact.subject, fact.relation, fact.target, fact.evidenceRef, .withdrawn, [], [])])
    try ProductWire.require(output.status == "valid")
    do {
        _ = try review.reviewedFacts(for: request, output: output, observed: request,
            context: context, currentSourceRevision: context.revision)
        throw ProductFailure.invalid
    } catch ProductFailure.denied {}
    let verified = SenseLintReviewCore(scopeRef: context.scopeRef, workId: context.workId,
        sourceRevision: context.revision, complete: true,
        entries: [(fact.id, fact.subject, fact.relation, fact.target, fact.evidenceRef, .verified, [], [])])
    func reconcile(_ second: SenseLintReviewCore, checked: Bool) throws -> [FactValidation.Fact] {
        let original: SenseLintReviewCore.Original = (fact.id, fact.subject, fact.relation, fact.target,
                                                     fact.evidenceRef, checked)
        return try SenseLintReviewCore.stageFacts(for: request, output: output, observed: request,
            context: context, currentSourceRevision: context.revision, requiredDevices: ["a", "b"],
            round: "sync", witnesses: [("a", "sync", verified, [original]), ("b", "sync", second, [original])],
            requirement: .init(context: context, packRef: "meetings/v1", subject: context.workId,
                               target: "pdf1", rows: [("path-0", "m2")]))
    }
    let accepted = try reconcile(verified, checked: true)
    try ProductWire.require(accepted == [fact])
    do {
        _ = try reconcile(verified, checked: false)
        throw ProductFailure.invalid
    } catch ProductFailure.uncertain {}
    do {
        _ = try reconcile(review, checked: true)
        throw ProductFailure.invalid
    } catch ProductFailure.denied {}
    print("matched checkpoint, paged evidence and withdrawal")
}

// The model only sees the references still supported at the instant of reuse.
private func replan(_ host: MeetingReview, context: ProductContext) throws {
    let plan = NextAction.Replan(scopeRef: "project", workId: "req1", revision: "s1",
        snapshotRef: "s1", targetRef: "pdf1", unresolved: nil, requiredRefs: ["m2"],
        evidence: [
            .init(ref: "m1", parents: 0, recorded: "v1", current: "v1", validFrom: 1, expiresAt: 5),
            .init(ref: "m2", parents: 1, recorded: "v1", current: "v1", validFrom: 1, expiresAt: 10)
        ], complete: true, authorized: true)
    let previous = NextAction.Input(snapshotRef: "s1", targetRef: "pdf1", coverage: "complete",
        evidenceRefs: ["m2"], cancelled: false, fulfilled: true, needsChoice: false, hasCandidate: true,
        remainingSteps: 2, remainingMs: 100, capabilities: ["observe"])
    let draft = NextAction.Replan(scopeRef: "project", workId: "req1", revision: "s1",
        snapshotRef: "s1", targetRef: "m2", unresolved: nil, requiredRefs: ["m2"],
        evidence: plan.evidence, complete: true, authorized: true)
    var running = previous
    running.targetRef = "m2"
    running.capabilities = ["propose"]
    func amend(at time: UInt64, attempt: String) throws -> NextAction.Replan.Assessment {
        try draft.assess(running, context: context, at: time, current: [("m2", "draft")],
            proposed: [("m2", "draft"), ("check", "v2")], baseRevision: "s1",
            observedAttempt: attempt, running: !running.fulfilled)
    }
    try ProductWire.require(amend(at: 4, attempt: "v1") == .reuse)
    running.fulfilled = false
    try ProductWire.require(amend(at: 4, attempt: "v1") == .replaceTail)
    try ProductWire.require(amend(at: 4, attempt: "old") == .hold)
    try ProductWire.require(amend(at: 5, attempt: "v1") == .replan)
    for (time, intent) in [(UInt64(4), "finish"), (UInt64(5), "observe")] {
        let current = try plan.prepare(previous, context: context, at: time)
        let next = try host.orchestrator.call(current, context: context)
        try ProductWire.require(next.intent == intent && next.evidenceRefs == (time == 4 ? ["m2"] : []))
    }
    var incomplete = plan
    incomplete.window = .init(snapshotRef: "s1", requiredThrough: 4, observedThrough: 4,
                              expectedCount: 3, positions: [0, 2])
    let missing = try incomplete.prepare(previous, context: context, at: 4)
    let hold = try host.orchestrator.call(missing, context: context)
    try ProductWire.require(hold.intent == "observe" && hold.evidenceRefs.isEmpty)
    let chain = (0..<33).map { index in
        NextAction.Replan.Evidence(ref: index == 32 ? "m2" : "parent\(index)", parents: 0,
            recorded: "v1", current: index == 0 ? "v2" : "v1", validFrom: 1, expiresAt: 10)
    }
    let wider = NextAction.Replan(scopeRef: context.scopeRef, workId: context.workId, revision: context.revision,
        snapshotRef: previous.snapshotRef, targetRef: previous.targetRef, unresolved: nil, requiredRefs: ["m2"],
        evidence: chain, complete: true, authorized: true, indexedParents: [[]] + (0..<32).map { [$0] })
    let refreshed = try wider.prepare(previous, context: context, at: 4)
    let next = try host.orchestrator.call(refreshed, context: context)
    try ProductWire.require(next.intent == "observe" && next.evidenceRefs.isEmpty)
    print("matched evidence expiry, changed provenance, late acceptance and duplicate effects")
}

private func measure<T: Equatable>(_ label: String, expected: T, operation: () throws -> T) throws {
    func sample() throws -> UInt64 {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try operation()
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        try ProductWire.require(result == expected)
        return elapsed
    }
    let first = try sample()
    var times = [UInt64]()
    times.reserveCapacity(10_000)
    for _ in 0..<10_000 { times.append(try sample()) }
    times.sort()
    var usage = rusage()
    try ProductWire.require(getrusage(RUSAGE_SELF, &usage) == 0)
    let rate = 10_000_000_000_000 / times.reduce(0, +)
    print("\(label),\(first),\(times[4999]),\(times[9499]),\(times[9899]),\(rate),\(usage.ru_maxrss)")
}

private struct Sample<P: ProductKernel>: Decodable {
    let input: P.Input
    let output: P.Output?
}

private func bench<P: ProductKernel>(_ product: P.Type, context: ProductContext) throws {
    let slug = String(P.schema.prefix { $0 != "/" })
    let data = try Data(contentsOf: URL(fileURLWithPath: "contracts/\(slug)/v1/cases.json"))
    let cases = try JSONDecoder().decode([Sample<P>].self, from: data)
    guard let sample = cases.first, let expected = sample.output else { throw ProductFailure.invalid }
    let port = ProductPort<P>()
    try measure(slug, expected: expected) { try port.call(sample.input, context: context) }
}

// Only outcome and equality of editions come from the workflow history. The
// meeting, the expected action and every substituted older edition are probes.
private func history(_ file: String, packages: String?) throws {
    struct Record: Codable {
        let outcome: String
        let edition: Int
        let earlier: Int?
    }
    let input = try FileHandle(forReadingFrom: URL(fileURLWithPath: file))
    defer { try? input.close() }
    let data = try input.read(upToCount: ProductWire.maxBytes + 1) ?? Data()
    let rows = try ProductWire.decode([Record].self, from: data)
    try ProductWire.require((1...1000).contains(rows.count))
    var host = MeetingReview()
    if let packages {
        for replace in adapters(URL(fileURLWithPath: packages, isDirectory: true)) { replace(&host) }
    }
    var correct = 0, rejected = 0, missed = 0
    for row in rows {
        try ProductWire.require(row.edition > 0 && ["success", "failure", "cancelled"].contains(row.outcome))
        var snapshot = MeetingReviewExample.snapshot()
        snapshot.target?.requiredRevision = String(row.edition)
        guard let doc = snapshot.confirmedDocument else { throw ProductFailure.invalid }
        func selection(_ edition: Int) -> MeetingReview.Selection {
            .init(workId: doc.workId, scopeRef: doc.scopeRef, revision: doc.revision,
                  documentId: doc.documentId, documentScope: doc.documentScope,
                  summary: "件名:計画\n日付:2026-12-24\n版:\(edition)")
        }
        snapshot.confirmedDocument = selection(row.edition)
        snapshot.reminder.fulfilled = row.outcome == "success"
        if row.outcome == "cancelled" { snapshot.wake.event.kind = "cancel" }
        let result = try run(host, snapshot)
        try ProductWire.require(result.score.verdict == "pass")
        switch (row.outcome, result.outcome) {
        case ("cancelled", .waiting(let wake)):
            try ProductWire.require(wake.reason == "cancelled" && wake.request == "none")
        case ("success", .reviewed(_, let plan, let gate)):
            try ProductWire.require(plan.intent == "finish" && gate.decision == "deny")
        case ("failure", .reviewed(_, let plan, let gate)):
            try ProductWire.require(plan.intent == "propose" && gate.decision == "reapprove")
        default: throw ProductFailure.invalid
        }
        correct += 1
        guard let earlier = row.earlier else { continue }
        try ProductWire.require(earlier > 0 && earlier != row.edition)
        // Isolate the version check from cancellation and approval decisions.
        snapshot.wake.event.kind = "wake"
        snapshot.reminder.fulfilled = true
        snapshot.confirmedDocument = selection(earlier)
        do {
            _ = try run(host, snapshot)
            missed += 1
        } catch ProductFailure.stale { rejected += 1 }
    }
    print("history matched=\(correct) rejectedOlder=\(rejected) missedOlder=\(missed)")
    if missed > 0 || rejected == 0 { exit(1) }
}

// Same immutable jobs, with all eight v1 ports replaced together. Clock the complete
// decision including the local process boundary, never an actual reminder or paid call.
private func workflow(_ directory: URL) async throws {
    var host = MeetingReview()
    for install in adapters(directory) { install(&host) }
    func step(_ id: String, after: [String] = []) -> MeetingReview.Step {
        .init(snapshot: MeetingReviewExample.snapshot(workId: id), after: after,
              evidence: MeetingReviewExample.observations(workId: id))
    }
    // The plan constrains the reads. Neither ordering nor a candidate's shortlist
    // proves that both dependencies passed their independent receipt checks.
    let procedure = try NextAction.Replan.Procedure(revision: "s1", entry: "open", goal: "c", steps: [
        .init(ref: "open", version: "s1", action: .observe, durationMs: 1),
        .init(ref: "a", version: "s1", action: .observe, durationMs: 50, after: ["open"]),
        .init(ref: "b", version: "s1", action: .observe, durationMs: 50, after: ["open"]),
        .init(ref: "c", version: "s1", action: .observe, durationMs: 50, after: ["a", "b"])
    ])
    let context = MeetingReviewExample.snapshot().context
    let plan = NextAction.Replan(scopeRef: context.scopeRef, workId: context.workId, revision: "s1",
        snapshotRef: "s1", targetRef: "c", unresolved: nil, requiredRefs: procedure.steps.map(\.ref),
        evidence: [.init(ref: "open", parents: 0, recorded: "s1", current: "s1", validFrom: 1, expiresAt: 5)],
        complete: true, authorized: true)
    let input = NextAction.Input(snapshotRef: "s1", targetRef: "c", coverage: "complete",
        evidenceRefs: ["open"], cancelled: false, fulfilled: false, needsChoice: false, hasCandidate: true,
        remainingSteps: 3, remainingMs: 100, capabilities: ["observe"])
    let schedule = try plan.schedule(input, context: context, at: 2, procedure: procedure,
                                     limits: .init(slots: 2, funds: 0, reserve: 0))
    guard case let .ready(reads) = schedule.decision, reads == ["a", "b"],
          schedule.elapsedMs == 100 else { throw ProductFailure.invalid }
    let proof = MeetingReviewExample.proof("r2")
    let jobs = [MeetingReviewExample.fixed("r2", recorded: proof, current: proof),
                step("b"), step("c", after: reads)]
    func inspect(_ engine: MeetingReview, _ plan: [MeetingReview.Step], _ slots: Int,
                 reads: Set<String>) async throws -> [MeetingReview.StepResult] {
        try await engine.workflow(plan, generation: 1, parallelism: slots, currentGeneration: { 1 }) { work, id in
            guard reads.contains(work), let selected = MeetingReviewExample.snapshot(workId: work).confirmedDocument,
                  selected.documentId == id else { throw ProductFailure.denied }
            return selected
        }
    }
    let all: Set<String> = ["a", "b", "c"]
    let expected = try await inspect(MeetingReview(), jobs, 1, reads: all)
    try ProductWire.require(expected.count == 3 && expected.allSatisfy(\.releasesDependents))
    for trial in 0..<5 {
        for slots in trial.isMultiple(of: 2) ? [1, 2] : [2, 1] {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try await inspect(host, jobs, slots, reads: all)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            try ProductWire.require(result == expected)
            print("workflow slots=\(slots) elapsed_ns=\(elapsed)")
        }
    }
    var interrupted = jobs
    interrupted[0] = MeetingReviewExample.fixed("r3", recorded: proof, current: proof)
    let changed = try await inspect(host, interrupted, 2, reads: ["b"])
    try ProductWire.require(changed == [.unverified, expected[1], .blocked])
    interrupted[0] = jobs[0]
    let live = try ResumePolicy.assessDelivery(deliveryID: "d", acknowledged: false, sessions: [])
    guard live == .unknown else { throw ProductFailure.invalid }
    interrupted[0].preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
        observedAt: jobs[0].snapshot.wake.now, complete: true, attempts: [.unknown], confirmedApproval: nil)
    interrupted[0].reentry = try ResumePolicy.assessReentry(history: [("one", "read", false)],
        nextStep: "read", cycle: ["read"], threshold: 1)
    let partial = try await inspect(host, interrupted, 2, reads: ["b"])
    guard case .inspected(.reconcile(_, "a", "op1"), _) = partial[0], partial[1] == expected[1],
          partial[2] == .blocked else { throw ProductFailure.invalid }
    interrupted[0].preflight = nil
    let held = try await inspect(host, interrupted, 2, reads: ["b"])
    try ProductWire.require(held == [.held(.stalled), expected[1], .blocked])
    var priced = jobs
    priced[0].snapshot.route.remainingCost = 100
    priced[0].snapshot.route.candidates[0].maxCost = 80
    var review = priced[0].snapshot.route
    review.candidates[0].maxCost = 40
    priced[0].requiredLater = [review]
    let reserved = try await inspect(host, priced, 2, reads: ["b"])
    guard case .inspected(.unroutable, _) = reserved[0], reserved[1] == expected[1],
          reserved[2] == .blocked else { throw ProductFailure.invalid }
    var noSelection = jobs
    noSelection[0].snapshot.target = nil
    noSelection[0].snapshot.confirmedDocument = nil
    noSelection[0].evidence = nil
    noSelection[0].preflight = .init(scopeRef: "project", workId: "a", revision: "s1", operationRef: "op1",
        observedAt: jobs[0].snapshot.wake.now, complete: true, attempts: [.unknown], confirmedApproval: nil)
    let key = ExecutionCheck.EffectKey(scopeRef: "project", workId: "a", causeRef: "cause", effectRef: "reminder",
                                       targetRef: "pdf1", targetRevision: "3")
    noSelection[0].effect = .init(key: key, history: .init(key: key, revision: "s1",
        observedAt: jobs[0].snapshot.wake.now, policyRef: "p1", authorized: true, complete: true, entries: []))
    let lost = try await inspect(host, noSelection, 2, reads: ["b"])
    try ProductWire.require(lost == [.inspected(.reconcile(scopeRef: "project", workId: "a",
                                                           operationRef: "op1"), nil), expected[1], .blocked])
    noSelection[0].snapshot.failedRead = .init(context: noSelection[0].snapshot.context, operationRef: "op1",
        failedReads: 1, attemptLimit: 2, initialSeconds: 4, capSeconds: 8, minimumSeconds: 3,
        remainingSeconds: 10, sample: 0)
    let retry = try await inspect(host, noSelection, 2, reads: ["b"])
    let reference = try await inspect(MeetingReview(), noSelection, 1, reads: ["b"])
    try ProductWire.require(retry == reference && retry == [
        .inspected(.recheck(scopeRef: "project", workId: "a", operationRef: "op1", afterSeconds: 3), nil),
        expected[1], .blocked])
    print("matched unresolved operation and bounded read delay after removing selection")
    var timed = jobs
    timed[0].requiredLater = [timed[0].snapshot.route]
    timed[0].serialRemainingMs = 149
    let limited = try await inspect(host, timed, 1, reads: ["b"])
    guard case let .inspected(.unroutable(choice), _) = limited[0],
          choice.excluded.first?.reason == "latency", limited[1] == expected[1],
          limited[2] == .blocked else { throw ProductFailure.invalid }
    timed[0].serialRemainingMs = 150
    let fits = try await inspect(host, timed, 2, reads: all)
    try ProductWire.require(fits == expected)

    var recurrence = jobs
    recurrence[0].verification?.causes = .init(baseline: "r1", target: "r2", findings: [
        .init(scopeRef: "project", causeRef: "unit", evidenceRef: "before",
              revision: "r1", lineageRef: "line", observed: 1),
        .init(scopeRef: "project", causeRef: "unit", evidenceRef: "after",
              revision: "r2", lineageRef: "line", observed: 5)
    ], complete: true)
    let repeated = try await inspect(host, recurrence, 2, reads: ["b"])
    try ProductWire.require(repeated == [.unverified, expected[1], .blocked])
    print("matched mandatory review slots and recurring failure after a passing report")
    print("matched workflow serial, parallel, changed report, recovery, stalled reentry and reserved budget")
}

@main
enum Proof {
    static func main() async throws {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "workflow" {
            return try await workflow(URL(fileURLWithPath: args[2], isDirectory: true))
        }
        if (3...4).contains(args.count), args[1] == "history" {
            return try history(args[2], packages: args.count == 4 ? args[3] : nil)
        }
        guard CommandLine.arguments.count == 2 else { throw ProductFailure.invalid }
        let name = CommandLine.arguments[1]
        let snapshot = MeetingReviewExample.snapshot()
        switch name {
        case "agents": try bench(MeetingExtraction.self, context: snapshot.context)
        case "evaluation": try bench(RunEvaluation.self, context: snapshot.context)
        case "graph": try bench(EvidenceQuery.self, context: snapshot.context)
        case "harness": try bench(ExecutionCheck.self, context: snapshot.context)
        case "loop": try bench(ResumePolicy.self, context: snapshot.context)
        case "model-router": try bench(RoutePolicy.self, context: snapshot.context)
        case "ontology": try bench(FactValidation.self, context: snapshot.context)
        case "orchestrator": try bench(NextAction.self, context: snapshot.context)
        case "integrated":
            let host = MeetingReview()
            let expected = Review(outcome: .reviewed(
                .init(status: "complete", sourceRef: "pdf1", fields: [
                    .init(field: "title", value: "計画", page: 1, start: 3, end: 5),
                    .init(field: "meetingDate", value: "2026-12-24", page: 1, start: 9, end: 19),
                    .init(field: "revision", value: "3", page: 1, start: 22, end: 23)
                ], gaps: []),
                .init(intent: "finish", reason: "confirmed", targetRef: "pdf1", evidenceRefs: ["m2"]),
                .init(decision: "deny", reason: "fulfilled", operationRef: "op1")),
                score: .init(verdict: "pass", violations: [], accepted: 0, evidenceRefs: [], missing: []))
            try measure(name, expected: expected) { try run(host, snapshot) }
        default: try swaps(URL(fileURLWithPath: name, isDirectory: true))
        }
    }
}
