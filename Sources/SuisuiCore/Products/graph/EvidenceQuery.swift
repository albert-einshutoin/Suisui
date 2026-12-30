import Foundation

enum EvidenceQuery: ProductKernel {
    private static func current(_ edge: Edge, _ input: Input) -> Bool {
        edge.validFrom <= input.validAt && (edge.validTo.map { input.validAt < $0 } ?? true)
            && edge.knownFrom <= input.knownAt && (edge.knownTo.map { input.knownAt < $0 } ?? true)
            && edge.target != input.startId && edge.target != edge.source
    }

    static func evaluate(_ input: Input) throws -> Output {
        try walk(input, index: visibleIndex(input))
    }

    // A single host-authorized snapshot. Only observation time may vary within this call.
    static func evaluatePair(_ input: Input, knownAt second: String) throws -> (Output, Output) {
        try validateInput(input)
        try ProductWire.require(ProductWire.utc(second))
        let index = try visibleIndex(input)
        var other = input
        other.knownAt = second
        let first = walk(input, index: index)
        let last = walk(other, index: index)
        try first.validate()
        try last.validate()
        return (first, last)
    }

    private static func visibleIndex(_ input: Input) throws -> [String: [Edge]] {
        var index: [String: [Edge]] = [:]
        var ids = Set<String>()
        for edge in input.edges.sorted(by: { $0.id < $1.id }) {
            try ProductWire.require(ids.insert(edge.id).inserted)
            if let end = edge.validTo { try ProductWire.require(edge.validFrom < end) }
            if let end = edge.knownTo { try ProductWire.require(edge.knownFrom < end) }
            // Validate the entire snapshot, but spend the traversal budget only on visible edges.
            guard edge.visible else { continue }
            index[edge.source, default: []].append(edge)
        }
        return index
    }

    private static func walk(_ input: Input, index: [String: [Edge]]) -> Output {
        var result = Output(sourceRevision: input.sourceRevision, coverage: input.coverage, bindings: [],
                            reason: input.coverage == "complete" ? nil : "source_incomplete")
        var visits = 0
        func partial(_ reason: String) -> Output {
            if result.coverage == "complete" {
                result.coverage = "partial"
                result.reason = reason
            }
            return result
        }
        // Each observation starts with independent traversal and result budgets.
        var paths: [(String, [Edge])] = [(input.startId, [])]
        while let (source, path) = paths.popLast() {
            let relation = path.isEmpty ? "thread" : "document"
            for edge in index[source] ?? [] {
                guard visits < input.maxEdges else { return partial("edge_limit") }
                visits += 1
                guard edge.relation == relation else { continue }
                guard current(edge, input) else { continue }
                if path.isEmpty {
                    guard input.maxDepth == 2 else { return partial("depth") }
                    paths.append((edge.target, [edge]))
                } else {
                    guard result.bindings.count < input.limit else { return partial("result_limit") }
                    let edges = path + [edge]
                    result.bindings.append(Binding(targetId: edge.target, edgeIds: edges.map(\.id),
                                                   evidenceRefs: edges.map(\.evidenceRef)))
                }
            }
        }
        return result
    }

    static func verify(_ output: Output, for input: Input) throws {
        guard output.sourceRevision == input.sourceRevision else { throw ProductFailure.stale }
        try ProductWire.bound(output.bindings.count <= input.limit)
        // A valid path alone cannot prove completeness or respect for the visit budget.
        // Only exchanged replies need this bounded, deterministic replay.
        guard try output == evaluate(input) else { throw ProductFailure.denied }
    }
}
