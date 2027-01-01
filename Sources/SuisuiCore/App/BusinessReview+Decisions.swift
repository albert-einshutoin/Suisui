import Foundation

extension BusinessReview {
    /// One immutable choice per topic and version. All strings are local references.
    /// The caller supplies authorized originals separately from the carried journal.
    struct Decision: Codable, Equatable {
        var id, scope, task, target, revision, policyRef, topic, value: String
        var decidedBy, evidenceRef, reasonRef, impactRef: String
        var reversible: Bool
        var validFrom, validUntil: String
        var rejected: [String] = []
        var supersedes: [String] = []
        var dependsOn: [String] = []
        var implementedIn, reviewedBy: String?

        func validate(scope: String, request: Request) throws {
            try ProductWire.require([id, self.scope, task, target, revision, policyRef, topic, value,
                decidedBy, evidenceRef, reasonRef, impactRef].allSatisfy(ProductWire.identifier)
                && [implementedIn, reviewedBy].compactMap { $0 }.allSatisfy(ProductWire.identifier)
                && ProductWire.utc(validFrom) && ProductWire.utc(validUntil) && validFrom < validUntil)
            for list in [rejected, supersedes, dependsOn] {
                try ProductWire.bound(list.count <= 32)
                try ProductWire.require(list.allSatisfy(ProductWire.identifier) && Set(list).count == list.count)
            }
            guard self.scope == scope, task == request.task, target == request.target,
                  id != "subject", !rejected.contains(value), !supersedes.contains(id), !dependsOn.contains(id)
            else { throw ProductFailure.denied }
        }
    }

    struct DecisionLog: Codable {
        struct Need: Codable {
            enum Kind: String, Codable { case choice, technical }
            enum Product: String, Codable, CaseIterable {
                case Yomikaji, NemuOki, TokiGraph, SenseLint, ExecLatch, EvalFolio, Mochiwaza, EriMichi
            }
            var topic: String
            var product: Product
            var kind: Kind
            var read: Bool
            var handled: Bool?
        }

        var scope: String
        var complete: Bool
        var records: [Decision]
        var needs: [Need]
        var append: [Decision]?
        var originals: [Decision]?
        var presented: [Presentation]?

        // An identical redelivery is idempotent. Never overwrite a decision in place.
        private func index(_ rows: [Decision], request: Request) throws -> [String: Decision] {
            try ProductWire.bound(rows.count <= 128)
            var byID = [String: Decision]()
            for row in rows {
                try row.validate(scope: scope, request: request)
                if let other = byID.updateValue(row, forKey: row.id), other != row {
                    throw ProductFailure.denied
                }
            }
            return byID
        }
    }

    struct Ticket: Codable, Equatable {
        let scope, task, target, revision, policyRef, topic: String
        let ids: [String]
        let due: String?
    }

    struct Presentation: Codable, Equatable {
        var ticket: Ticket
        var event: String
        var consumed: Bool
        var lastActivity: String
        var lastReminder: String?
        var attempts, limit, quietSeconds: Int
    }

    struct FollowUp: Codable {
        let ticket: Ticket
        var afterSeconds, attempt: Int?
    }

    struct DecisionReport: Codable {
        var records: [Decision]
        var reused = [String]()
        var ask = [String]()
        var verify = [String]()
        var invalidated = [String]()
        var open = [FollowUp]()
        var resolved: Bool { open.isEmpty && verify.isEmpty }
    }
}

extension BusinessReview.DecisionLog {
    private typealias Plan = NextAction.Replan
    typealias Decision = BusinessReview.Decision

    func review(_ request: BusinessReview.Request, now: String, eligible: Bool) throws -> BusinessReview.DecisionReport {
        guard let snapshot = request.snapshot else { throw ProductFailure.invalid }
        let context = ProductContext(requestId: request.target, scopeRef: scope, workId: request.task,
                                     revision: snapshot.currentRevision)
        try context.validate()
        try ProductWire.bound(needs.count <= 32 && (presented?.count ?? 0) <= 32)
        try ProductWire.require(!needs.isEmpty && needs.allSatisfy {
            ProductWire.identifier($0.topic) && ProductWire.identifier($0.product.rawValue + "/" + $0.topic)
        })
        let topics = Dictionary(grouping: needs, by: \.topic)
        try ProductWire.require(topics.values.allSatisfy { group in group.allSatisfy { $0.kind == group.first?.kind } })
        let journal = try index(records + (append ?? []), request: request)
        let source = try index(originals ?? [], request: request)
        guard journal.allSatisfy({ id, row in source[id].map { $0 == row } ?? true }),
              (append ?? []).allSatisfy({ source[$0.id] == $0 }) else { throw ProductFailure.denied }
        var report = BusinessReview.DecisionReport(records: journal.values.sorted { $0.id < $1.id })
        // Partial history must neither silence a question nor trigger another presentation.
        guard complete, eligible, snapshot.revision == snapshot.currentRevision, originals != nil, journal == source else {
            report.verify = topics.keys.sorted()
            return report
        }
        let retired = Set(journal.values.flatMap(\.supersedes)).intersection(journal.keys)
        let active = Dictionary(grouping: report.records.filter { !retired.contains($0.id) }, by: \.topic)
        var invalid = retired
        var disputed = Set<String>()
        for (topic, rows) in active {
            // Validate each branch before resolving disagreements. A conflict among
            // two current answers must not hide an expired third branch.
            var values = Set<String>()
            for row in rows {
                guard let original = source[row.id] else { throw ProductFailure.uncertain }
                let check = SenseLintReviewCore(scopeRef: scope, workId: request.task, sourceRevision: snapshot.revision,
                    complete: true, entries: [(original.id, original.target, original.topic, original.value,
                                               original.evidenceRef, .verified, [], [])])
                let fact = SenseLintReviewCore.DecisionRecord(id: row.id, subject: row.target, questionRef: row.topic,
                    evidenceRef: row.evidenceRef, state: .explicit(value: row.value,
                        premises: ["revision": row.revision, "policy": row.policyRef],
                        validFrom: row.validFrom, validUntil: row.validUntil))
                let result = try check.assessDecision(context: context, currentSourceRevision: snapshot.currentRevision,
                    subject: request.target, questionRef: topic,
                    currentPremises: ["revision": snapshot.currentRevision, "policy": snapshot.policyRef], at: now, records: [fact])
                if case .reusable(let value, _) = result { values.insert(value) }
                else { invalid.insert(row.id) }
            }
            if values.count > 1 || rows.contains(where: { invalid.contains($0.id) }) {
                disputed.formUnion(rows.map(\.id))
            }
        }
        // Ask about the conflicting choices themselves. Recheck their consumers.
        for row in journal.values where !disputed.isDisjoint(with: row.dependsOn) { invalid.insert(row.id) }
        let blocked = try impact(journal, invalid: invalid, snapshot: snapshot, request: request)
        report.invalidated = blocked.sorted()
        let noHead = Set(journal.values.map(\.topic)).subtracting(active.keys)
        let choices = needs.filter { $0.kind == .choice && !noHead.contains($0.topic) }
        report.verify = topics.keys.filter { topics[$0]?.first?.kind == .technical || noHead.contains($0) }.sorted()
        let candidates = Set(choices.map(\.topic))
        let answers = report.records.filter { !retired.contains($0.id) && candidates.contains($0.topic) }
        let resolutions = try resolve(choices, answers: answers, context: context, snapshot: snapshot, blocked: blocked)
        var previous = [String: BusinessReview.Presentation]()
        for notice in presented ?? [] {
            let ticket = notice.ticket
            try ProductWire.require([ticket.scope, ticket.task, ticket.target, ticket.revision, ticket.policyRef,
                ticket.topic, notice.event].allSatisfy(ProductWire.identifier) &&
                ticket.ids.allSatisfy(ProductWire.identifier) && Set(ticket.ids).count == ticket.ids.count)
            guard ticket.scope == scope, ticket.task == request.task, ticket.target == request.target
            else { throw ProductFailure.denied }
            if let other = previous.updateValue(notice, forKey: ticket.topic), other != notice {
                throw ProductFailure.denied
            }
        }
        for resolution in resolutions {
            let topic = resolution.group.key.question.decision
            switch resolution.advice {
            case .reuse(_, let ids):
                report.reused += ids
            case .revalidate:
                report.verify.append(topic)
            case .ask(let prompt):
                let ticket = BusinessReview.Ticket(scope: scope, task: request.task, target: request.target,
                    revision: snapshot.revision, policyRef: snapshot.policyRef, topic: topic,
                    ids: prompt.records.map(\.ref), due: request.due)
                var follow = BusinessReview.FollowUp(ticket: ticket)
                if let item = previous[topic], item.ticket == ticket {
                    let input = ResumePolicy.Input(snapshot: .init(state: "waiting", remainingSteps: 1),
                        event: .init(id: item.event, kind: "wake", consumed: item.consumed), now: now)
                    switch try ResumePolicy.assessReminder(input, reason: .decision, due: request.due,
                        lastActivity: item.lastActivity, lastReminder: item.lastReminder, attempts: item.attempts,
                        limit: item.limit, quietSeconds: item.quietSeconds) {
                    case .remind(let attempt): follow.attempt = attempt
                    case .wait(let seconds): follow.afterSeconds = seconds
                    case .stopped, .step: break
                    case .reevaluate: report.verify.append(topic)
                    }
                } else {
                    report.ask.append(topic)
                }
                report.open.append(follow)
            case .waiting, .remind:
                // Presentations are scheduled once by ResumePolicy, not two independent clocks.
                throw ProductFailure.invalid
            }
        }
        return report
    }

    private func impact(_ journal: [String: Decision], invalid: Set<String>,
                        snapshot: BusinessReview.Snapshot, request: BusinessReview.Request) throws -> Set<String> {
        func key(_ id: String) throws -> EvidenceQuery.DecisionVersion {
            guard let row = journal[id] else { throw ProductFailure.uncertain }
            return .init(id: id, version: row.revision)
        }
        var recheck = invalid
        let graph = try journal.values.compactMap { row -> EvidenceQuery.DecisionRecord? in
            guard row.supersedes.allSatisfy({ journal[$0].map { $0.topic == row.topic } ?? true })
            else { throw ProductFailure.denied }
            // Omit a node with a missing parent. Its descendants still refer to that
            // node, so TokiGraph holds their ancestry without losing other topics.
            guard (row.supersedes + row.dependsOn).allSatisfy({ journal[$0] != nil }) else {
                recheck.insert(row.id)
                return nil
            }
            return try EvidenceQuery.DecisionRecord(key: key(row.id), supersedes: row.supersedes.map(key),
                dependsOn: row.dependsOn.map(key), visible: true)
        }
        let cut = EvidenceQuery.Snapshot(scopeRef: scope, workId: request.task, revision: snapshot.revision,
            sourceRevision: snapshot.currentRevision, accessRevision: snapshot.policyRef, startId: request.target)
        let result = try EvidenceQuery.decisionRechecks(in: graph, invalid: Set(recheck.map(key)),
            sourceRevision: snapshot.revision, complete: true, maxEdges: 4096, snapshot: cut, currentSnapshot: { cut })
        return Set(result.map(\.id))
    }

    private func resolve(_ choices: [Need], answers: [Decision], context: ProductContext,
                         snapshot: BusinessReview.Snapshot, blocked: Set<String>) throws -> [Plan.Resolution] {
        guard !choices.isEmpty else { return [] }
        func key(_ topic: String) -> Plan.QuestionKey {
            .init(scope: scope, work: context.workId, goal: context.requestId,
                  question: .init(subject: "subject", decision: topic, basis: context.revision), dueAt: nil)
        }
        // The subject and answer proofs have already been checked at the host's clock instant.
        // Scope these ephemeral proofs to one planning step; they cannot be replayed later.
        let subject = Plan.Evidence(ref: "subject", parents: 0, recorded: context.revision,
                                    current: context.revision, validFrom: 0, expiresAt: 1)
        let evidence = [subject] + answers.map { row in
            Plan.Evidence(ref: row.id, parents: 0, recorded: row.revision,
                          current: blocked.contains(row.id) ? nil : context.revision, validFrom: 0, expiresAt: 1)
        }
        let plan = Plan(scopeRef: scope, workId: context.workId, revision: context.revision,
            snapshotRef: snapshot.revision, targetRef: context.requestId, unresolved: nil,
            requiredRefs: [subject.ref], evidence: evidence, complete: true, authorized: true,
            indexedParents: Array(repeating: [], count: evidence.count))
        let input = NextAction.Input(snapshotRef: snapshot.revision, targetRef: context.requestId, coverage: "complete",
            evidenceRefs: [subject.ref], cancelled: false, fulfilled: false, needsChoice: true, hasCandidate: false,
            remainingSteps: 1, remainingMs: 1, capabilities: ["ask"])
        let inquiries = choices.map { Plan.Inquiry(source: $0.product.rawValue + "/" + $0.topic, kind: .choice(key($0.topic))) }
        let records = answers.map { Plan.DecisionRecord(key: key($0.topic), ref: $0.id, version: $0.revision,
                                                       state: .explicit($0.value)) }
        guard case let .reviewed(groups, _, _) = try plan.resolveQuestions(input, context: context, at: 0,
            inquiries: inquiries, records: records) else { throw ProductFailure.uncertain }
        return groups
    }
}
