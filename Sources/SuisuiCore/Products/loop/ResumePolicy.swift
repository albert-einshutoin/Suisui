import Foundation

enum ResumePolicy: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        try checkOperation(input)
    }

    private static func checkOperation(_ input: Input) throws {
        let state = input.snapshot
        let event = input.event
        if state.state == "awaiting_result" || state.state == "reconciling" {
            try ProductWire.require(state.operationRef != nil)
        }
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
}
