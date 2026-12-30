import Foundation

enum RoutePolicy: ProductKernel {
    // This is also the capability gate used by the voice adapter before any calibration exists.
    struct Availability {
        var id: String
        var local, allowsLocalData, requiresNetwork, ready, eligible: Bool
    }

    static func filter(
        _ entries: [Availability], localOnly: Bool, network: Bool
    ) -> (included: [Availability], excluded: [Exclusion]) {
        var included = [Availability]()
        var excluded = [Exclusion]()
        // v1 cannot distinguish auxiliary traffic from a transfer of local-only data.
        let canUseNetwork = network && !localOnly
        for (id, group) in Dictionary(grouping: entries, by: \.id).sorted(by: { $0.key < $1.key }) {
            guard group.count == 1, let item = group.first else {
                excluded.append(Exclusion(id: id, reason: "duplicate_id"))
                continue
            }
            if localOnly && !(item.local && item.allowsLocalData) {
                excluded.append(Exclusion(id: id, reason: "data_zone"))
            } else if !canUseNetwork && (!item.local || item.requiresNetwork) {
                excluded.append(Exclusion(id: id, reason: "network"))
            } else if !item.ready {
                excluded.append(Exclusion(id: id, reason: "not_ready"))
            } else if !item.eligible {
                excluded.append(Exclusion(id: id, reason: "capability"))
            } else {
                included.append(item)
            }
        }
        return (included, excluded)
    }

    static func evaluate(_ input: Input) throws -> Output {
        guard input.now < input.validUntil else { throw ProductFailure.stale }
        let availability = input.candidates.map {
            Availability(id: $0.id, local: $0.local, allowsLocalData: $0.allowsLocalData,
                         requiresNetwork: $0.requiresNetwork, ready: $0.ready, eligible: $0.eligible)
        }
        let checked = filter(availability, localOnly: input.zone == "local_only", network: input.network)
        let ids = Set(checked.included.map(\.id))
        var exclusions = checked.excluded
        var qualified = [Candidate]()
        for candidate in input.candidates where ids.contains(candidate.id) {
            let reason: String
            if !candidate.local && !input.allowRemote {
                reason = "consent"
            } else if candidate.maxCost.map({ $0 <= input.remainingCost && $0 >= candidate.expectedCost }) != true {
                reason = "cost"
            } else if candidate.p95Ms > input.remainingMs || input.remainingMs == 0 {
                reason = "latency"
            } else if candidate.qualityBps < input.minimumBps {
                reason = "quality"
            } else {
                qualified.append(candidate)
                continue
            }
            exclusions.append(Exclusion(id: candidate.id, reason: reason))
        }
        exclusions.sort { $0.id < $1.id }
        if input.ambiguous { return Output(decision: "clarify", reason: "ambiguous", excluded: exclusions) }
        guard let best = qualified.min(by: {
            ($0.expectedCost, $0.p95Ms, $0.id) < ($1.expectedCost, $1.p95Ms, $1.id)
        }) else {
            return Output(decision: "abstain", reason: "no_eligible_route", excluded: exclusions)
        }
        return Output(decision: "select", reason: "qualified", selectedId: best.id,
                      calibrationRef: best.calibrationRef, excluded: exclusions)
    }

    static func verify(_ output: Output, for input: Input) throws {
        // The bounded snapshot determines the winner and every exclusion, even for non-selections.
        let expected = try evaluate(input)
        if output.decision != "select" {
            try ProductWire.require(output.selectedId == nil && output.calibrationRef == nil)
        }
        guard output == expected else { throw ProductFailure.denied }
    }
}
