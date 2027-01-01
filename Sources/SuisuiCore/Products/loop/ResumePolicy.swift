import Foundation

enum ResumePolicy: ProductKernel {
    enum Reentry: Equatable, Sendable {
        case none, progressing, stalled, unknown
    }

    enum Delivery: Equatable, Sendable {
        case acknowledged, running(sessionID: String), unknown
    }

    private static let maxRecords = 10_000

    /// Host-verified identity for one investigation, distinct from its individual wakes.
    struct Cause: Hashable, Sendable {
        let scopeRef, causeID, episodeID: String

        func validate() throws {
            try ProductWire.require([scopeRef, causeID, episodeID].allSatisfy(ProductWire.identifier))
        }
    }

    enum CauseMatch: Equatable, Sendable {
        case existing(workId: String), unseen, unknown
    }

    /// Inspect one committed index. A match routes evidence to the original work.
    /// It does not consume an event, claim the work, or authorize dispatch.
    static func assessCause(_ cause: Cause, bindings: [(cause: Cause, workId: String)],
                            complete: Bool) throws -> CauseMatch {
        try ProductWire.bound(bindings.count <= maxRecords)
        try cause.validate()
        var owner: String?
        for binding in bindings {
            try binding.cause.validate()
            try ProductWire.require(ProductWire.identifier(binding.workId))
            guard binding.cause == cause else { continue }
            if let owner, owner != binding.workId { throw ProductFailure.denied }
            owner = binding.workId
        }
        // A reversed collision would route a late result to a different episode.
        if let owner, bindings.contains(where: {
            $0.workId == owner && $0.cause.scopeRef == cause.scopeRef && $0.cause != cause
        }) { throw ProductFailure.denied }
        guard complete else { return .unknown }
        if let owner { return .existing(workId: owner) }
        return .unseen
    }

    /// One committed window for one work item. A nil next step means no re-entry.
    /// Progress is verified advancement during that occurrence, not a changed revision.
    static func assessReentry(
        history: [(occurrenceID: String, step: String, progress: Bool?)],
        nextStep: String?, cycle: [String], ignoring: [String] = [], threshold: Int
    ) throws -> Reentry {
        try ProductWire.require(!cycle.isEmpty && threshold > 0)
        try ProductWire.bound(history.count <= maxRecords && ignoring.count <= maxRecords &&
                              threshold <= maxRecords / cycle.count)
        try ProductWire.require(cycle.allSatisfy(ProductWire.identifier) &&
                                ignoring.allSatisfy(ProductWire.identifier))
        if let nextStep { try ProductWire.require(ProductWire.identifier(nextStep)) }
        let skipped = Set(ignoring)
        try ProductWire.require(skipped.isDisjoint(with: cycle))
        var seen: Set<String> = []
        for record in history {
            try ProductWire.require(ProductWire.identifier(record.occurrenceID) &&
                                    ProductWire.identifier(record.step))
            guard seen.insert(record.occurrenceID).inserted else { throw ProductFailure.stale }
        }
        guard nextStep == cycle.first else { return .none }
        var remaining = threshold * cycle.count
        var progress = Reentry.stalled
        for record in history.reversed() {
            // Ignoring a step changes the pattern, not the evidence of progress.
            if record.progress == true { progress = .progressing }
            if record.progress == nil && progress == .stalled { progress = .unknown }
            if skipped.contains(record.step) { continue }
            remaining -= 1
            guard record.step == cycle[remaining % cycle.count] else { return .none }
            if remaining == 0 { return progress }
        }
        return .none
    }

    /// Inspect a previously attempted delivery. The host must scope and verify the
    /// receipt and live-session bindings. No result grants permission to dispatch.
    static func assessDelivery(
        deliveryID: String, acknowledged: Bool, sessions: [(deliveryID: String, sessionID: String)]
    ) throws -> Delivery {
        try ProductWire.require(ProductWire.identifier(deliveryID))
        try ProductWire.bound(sessions.count <= maxRecords)
        var active: String?
        for session in sessions {
            try ProductWire.require(ProductWire.identifier(session.deliveryID) &&
                                    ProductWire.identifier(session.sessionID))
            guard session.deliveryID == deliveryID else { continue }
            if let active, active != session.sessionID { throw ProductFailure.denied }
            active = session.sessionID
        }
        if acknowledged { return .acknowledged }
        if let active { return .running(sessionID: active) }
        return .unknown
    }

    /// The host binds owner, reason and due to the work revision and original operation.
    /// Only the deadline projects onto v1. A redelivery cannot revise the saved timer.
    static func exception(_ input: Input, owner: String, reason: String, due: String) throws -> Output {
        try input.validate()
        try ProductWire.require(ProductWire.identifier(owner) && ProductWire.identifier(reason) &&
                                ProductWire.utc(due))
        var bound = input
        if !input.event.consumed && input.snapshot.state == "waiting" {
            bound.snapshot.wakeAt = due
        }
        return try evaluate(bound)
    }

    enum WaitReason: String, Sendable {
        case decision, approval, external, invalidated
    }

    enum Reminder: Equatable, Sendable {
        case wait(seconds: Int), remind(attempt: Int), stopped, reevaluate
        case step(Output)
    }

    /// Probe a dedicated reminder timer, not the work's v1 wakeAt.
    /// The host claims (episode, attempt) before delivery.
    /// Reads, retries and agent messages neither count as progress nor reset attempts.
    static func assessReminder(
        _ input: Input, reason: WaitReason, due: String?, lastActivity: String,
        lastReminder: String?, attempts: Int, limit: Int, quietSeconds: Int
    ) throws -> Reminder {
        try validateInput(input)
        try ProductWire.require(attempts >= 0 && limit >= 0 && quietSeconds > 0 &&
                                (attempts == 0) == (lastReminder == nil) && ProductWire.utc(lastActivity))
        try ProductWire.bound(attempts <= maxRecords && limit <= maxRecords)
        if let lastReminder { try ProductWire.require(ProductWire.utc(lastReminder)) }
        if let due { try ProductWire.require(ProductWire.utc(due)) }

        // Preserve v1 priority and return its one decision, never an additional notification.
        let state = input.snapshot
        if input.event.consumed || state.operationRef != nil ||
            (input.event.kind != "wake" && input.event.kind != "resume") {
            return .step(try evaluate(input))
        }
        guard state.state == "waiting", state.remainingSteps > 0 else { return .stopped }
        if reason == .invalidated { return .reevaluate }
        guard reason != .external, attempts < limit else { return .stopped }

        let anchor = max(lastActivity, lastReminder ?? lastActivity)
        guard anchor <= input.now else { throw ProductFailure.stale }
        let now = try Date(input.now, strategy: .iso8601)
        let elapsed = now.timeIntervalSince(try Date(anchor, strategy: .iso8601))
        var delay = quietSeconds - Int(elapsed)
        // A deadline can advance the first reminder. An expired deadline cannot bypass spacing.
        if attempts == 0, let due {
            let deadline = try Date(due, strategy: .iso8601)
            delay = min(delay, Int(deadline.timeIntervalSince(now)))
        }
        return delay > 0 ? .wait(seconds: delay) : .remind(attempt: attempts + 1)
    }

    /// A relative delay for a transiently failed, read-only reconciliation.
    /// The host supplies a recorded nonnegative sample and a monotonic time budget.
    /// A nil result leaves the operation unresolved. No retry is dispatched here.
    static func nextReadDelay(
        for state: State, operationRef: String, failedReads: Int, attemptLimit: Int,
        initialSeconds: Int, capSeconds: Int, minimumSeconds: Int, remainingSeconds: Int, sample: Int
    ) throws -> Int? {
        try state.validate()
        try checkPendingReference(state)
        try ProductWire.require(ProductWire.identifier(operationRef) && failedReads > 0 && attemptLimit > 0 &&
                                initialSeconds > 0 && capSeconds >= initialSeconds &&
                                minimumSeconds >= 0 && remainingSeconds >= 0 && sample >= 0)
        guard state.state == "reconciling" else { return nil }
        guard state.operationRef == operationRef else { throw ProductFailure.stale }
        guard state.remainingSteps > 0, failedReads < attemptLimit, minimumSeconds <= capSeconds else {
            return nil
        }
        // Stop at the cap even for an extreme attempt count. Never shorten a server minimum.
        var upper = initialSeconds
        var round = 1
        while round < failedReads && upper < capSeconds {
            upper += min(upper, capSeconds - upper)
            round += 1
        }
        // Keep at least half the window so short samples do not spend the entire read budget early.
        let lower = max(1, minimumSeconds, upper / 2)
        let delay = lower + sample % (max(lower, upper) - lower + 1)
        return delay < remainingSeconds ? delay : nil
    }

    static func validateInput(_ input: Input) throws {
        try input.validate()
        try checkOperation(input)
    }

    private static func checkPendingReference(_ state: State) throws {
        if state.state == "awaiting_result" || state.state == "reconciling" {
            try ProductWire.require(state.operationRef != nil)
        }
    }

    private static func checkOperation(_ input: Input) throws {
        let state = input.snapshot
        let event = input.event
        try checkPendingReference(state)
        // A redelivered result must be well-formed, but its attempt may already have been cleared.
        let isResult = ["accepted", "confirmed_absent", "timeout"].contains(event.kind)
        try ProductWire.require(isResult == (event.operationRef != nil))
        if isResult && !event.consumed && event.operationRef != state.operationRef {
            throw ProductFailure.stale
        }
    }

    static func evaluate(_ input: Input) throws -> Output {
        // Keep direct evaluation safe even when called without the port's preflight.
        try checkOperation(input)
        var state = input.snapshot
        let event = input.event
        func idle(_ reason: String) -> Output {
            Output(state: state, request: "none", reason: reason)
        }
        func request(_ action: String, _ reason: String) throws -> Output {
            state.wakeAt = nil
            guard state.remainingSteps > 0 else {
                state.state = "paused"
                return idle("exhausted")
            }
            let id = event.id + "/" + action
            try ProductWire.bound(id.utf8.count <= 256)
            state.remainingSteps -= 1
            return Output(state: state, request: action, reason: reason, requestId: id)
        }
        if event.consumed { return idle("duplicate") }
        if event.kind == "accepted" || event.kind == "confirmed_absent" {
            state.operationRef = nil
        }
        // Closing the work retires the timer, never an unresolved attempt.
        if state.state == "done" || event.kind == "cancel" || event.kind == "accepted" {
            state.state = "done"
            state.wakeAt = nil
            if state.operationRef != nil { return idle("unresolved") }
            if event.kind == "accepted" { return idle("accepted") }
            return idle(event.kind == "cancel" ? "cancelled" : "terminal")
        }
        if state.operationRef != nil {
            if state.state == "paused" { return idle("exhausted") }
            state.state = "reconciling"
            return try request("reconcile", "unresolved")
        }
        if state.state == "paused" && event.kind != "facts" { return idle("waiting") }
        if state.state == "waiting", event.kind != "facts" {
            guard let wake = state.wakeAt else { return idle("waiting") }
            if input.now < wake { return idle("early") }
        }
        state.state = "ready"
        return try request("observe", event.kind == "facts" ? "refreshed" : "wake")
    }

    static func verify(_ output: Output, for input: Input) throws {
        // A successful exchange must describe the entire deterministic step, including idle outcomes.
        let expected = try evaluate(input)
        guard output.request == expected.request else { throw ProductFailure.denied }
        try ProductWire.require(output == expected)
    }

    /// Compare the same unresolved operation before resuming on another device.
    /// The host separately checks work identity, revision and the consumption ledger.
    static func validateHandoff(previous: State, restored: State) throws {
        try previous.validate()
        try restored.validate()
        try ProductWire.require(previous.operationRef != nil && restored.operationRef != nil)
        guard previous.operationRef == restored.operationRef, previous.state == restored.state,
              previous.wakeAt == restored.wakeAt, restored.remainingSteps <= previous.remainingSteps else {
            throw ProductFailure.stale
        }
    }

    // Replay one recorded kernel decision. A host edit starts a new segment.
    // Validate before equality: Swift equates some non-ASCII spellings of IDs.
    static func verifyRecordedStep(_ input: Input, after previous: State,
                                   recorded: Result<Output, ProductFailure>) throws -> State {
        try previous.validate()
        try input.validate()
        guard input.snapshot == previous else { throw ProductFailure.stale }
        switch recorded {
        case .success(let output):
            try output.validate()
            try verify(output, for: input)
            return output.state
        case .failure(let code):
            do {
                _ = try evaluate(input)
            } catch let failure as ProductFailure {
                try ProductWire.require(failure == code)
                return previous
            }
            throw ProductFailure.invalid
        }
    }

    /// Transient audit of one contiguous, successful segment. No host ledger or delivery.
    struct Replay {
        private var identity: (scope: String, work: String)?
        private var previous: State?
        private var seen: [String: Event] = [:]
        private var occurrences: [String: String] = [:]
        private var deliveries: Set<String> = []
        private var remainingBytes = 16 * ProductWire.maxBytes
        private var remainingRecords = maxRecords

        typealias Record = (request: Data, response: Data, occurrenceID: String)

        // Both cuts have already passed verifyCheckpoint for the same scope and work.
        // Each output is determined by its input. JSON object order need not survive storage.
        static func firstConflict(_ committed: [Record], _ candidate: [Record],
                                  delivered: [String], retained: [String]) throws -> Int? {
            for (index, old) in committed.enumerated() {
                guard index < candidate.count else { return index }
                let new = candidate[index]
                guard old.occurrenceID == new.occurrenceID else { return index }
                if old.request == new.request { continue }
                let a = try ProductWire.decode(ProductWire.Request<Input>.self, from: old.request)
                let b = try ProductWire.decode(ProductWire.Request<Input>.self, from: new.request)
                guard a.schema == b.schema, a.scopeRef == b.scopeRef, a.workId == b.workId,
                      a.requestId == b.requestId, a.revision == b.revision, a.input == b.input else {
                    return index
                }
            }
            return Set(delivered).isSubset(of: Set(retained)) ? nil : candidate.count
        }

        mutating func append(request raw: Data, response: Data, occurrenceID: String? = nil) throws {
            try ProductWire.bound(remainingRecords > 0 && raw.count <= remainingBytes &&
                                  response.count <= remainingBytes - raw.count)
            let request = try ProductWire.decode(ProductWire.Request<Input>.self, from: raw)
            guard request.schema == ResumePolicy.schema else { throw ProductFailure.unsupported }
            let context = ProductContext(requestId: request.requestId, scopeRef: request.scopeRef,
                                         workId: request.workId, revision: request.revision)
            // Validate both envelopes and the full transition before comparing IDs.
            let port = ProductPort<ResumePolicy> { _ in response }
            let output = try port.call(request.input, context: context)
            if let identity, identity.scope != context.scopeRef || identity.work != context.workId {
                throw ProductFailure.denied
            }
            if let previous, previous != request.input.snapshot { throw ProductFailure.stale }
            let event = request.input.event
            // Only the host can bind transport IDs to a single, durable firing.
            let key = occurrenceID ?? event.id
            if occurrenceID != nil {
                try ProductWire.require(ProductWire.identifier(key))
                if let bound = occurrences[event.id] { try ProductWire.require(bound == key) }
            }
            if let first = seen[key] {
                try ProductWire.require(first.kind == event.kind && first.operationRef == event.operationRef)
                guard event.consumed else { throw ProductFailure.stale }
            } else {
                guard !event.consumed else { throw ProductFailure.unavailable }
                seen[key] = event
            }
            if occurrenceID != nil {
                occurrences[event.id] = key
                if let id = output.requestId { deliveries.insert(id) }
            }
            identity = (context.scopeRef, context.workId)
            previous = output.state
            remainingBytes -= raw.count + response.count
            remainingRecords -= 1
        }

        /// Compare a single committed cut. A receipt's authenticity is a host check.
        func verifyCheckpoint(scopeRef: String, workId: String, snapshot: Data, consumed: [String],
                              pending: [String], delivered: [String]) throws {
            try ProductWire.require(ProductWire.identifier(scopeRef) && ProductWire.identifier(workId))
            guard let identity, let previous else { throw ProductFailure.invalid }
            guard identity.scope == scopeRef, identity.work == workId else { throw ProductFailure.denied }
            let saved = try ProductWire.decode(State.self, from: snapshot)
            try saved.validate()
            guard saved == previous else { throw ProductFailure.stale }
            try ProductWire.bound(consumed.count <= maxRecords && pending.count <= maxRecords &&
                                  delivered.count <= maxRecords - pending.count)
            func match(_ ids: [String], _ expected: Set<String>) throws {
                try ProductWire.require(ids.allSatisfy(ProductWire.identifier))
                let actual = Set(ids)
                try ProductWire.require(actual.count == ids.count && actual.isSubset(of: expected))
                guard actual == expected else { throw ProductFailure.unavailable }
            }
            try match(consumed, Set(seen.keys))
            try match(pending + delivered, deliveries)
        }
    }
}
