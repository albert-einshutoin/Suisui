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

    private struct Index {
        var roots: [Int] = []
        var children: [String: [Int]] = [:]
    }

    // Local only. The host binds accessRevision to the principal and permission generation,
    // including revoke/regrant cycles. None of these checks can replace authorization at use.
    // startId is the authorized graph root, independent of the enclosing workId.
    struct Snapshot: Equatable {
        let scopeRef, workId, revision, sourceRevision, accessRevision, startId: String

        func validate() throws {
            try ProductWire.require([scopeRef, workId, revision, sourceRevision, accessRevision, startId]
                .allSatisfy(ProductWire.identifier))
        }

        fileprivate func validate(for input: Input) throws {
            try validate()
            guard startId == input.startId else { throw ProductFailure.denied }
            guard sourceRevision == input.sourceRevision else { throw ProductFailure.stale }
        }

        func check(_ current: Snapshot) throws {
            try current.validate()
            guard current.scopeRef == scopeRef, current.workId == workId,
                  current.startId == startId, current.accessRevision == accessRevision else { throw ProductFailure.denied }
            guard current == self else { throw ProductFailure.stale }
        }
    }

    // Host-confirmed identities. A new observation of the same occurrence adds a path.
    struct Occurrence: Hashable {
        let causeId, versionId, occurrenceId: String
    }

    // The snapshot's sourceRevision covers both the graph and its document-edge assignments.
    // Look up only complete, visible paths so hidden or future assignments cannot affect a result.
    static func occurrences(_ input: Input, byDocumentEdge: [String: Occurrence],
                            snapshot: Snapshot, currentSnapshot: () throws -> Snapshot) throws
        -> [Occurrence: [Binding]] {
        try validateInput(input)
        try snapshot.validate(for: input)
        try snapshot.check(currentSnapshot())
        let output = try evaluate(input)
        try output.validate()
        guard output.coverage == "complete" else { throw ProductFailure.uncertain }
        let groups = try Dictionary(grouping: output.bindings) { binding in
            guard let id = binding.edgeIds.last, let event = byDocumentEdge[id] else {
                throw ProductFailure.uncertain
            }
            try ProductWire.require([event.causeId, event.versionId, event.occurrenceId]
                .allSatisfy(ProductWire.identifier))
            return event
        }
        try snapshot.check(currentSnapshot())
        return groups
    }

    // Host-issued identities for immutable versions, not display names or wall-clock times.
    struct ArtifactVersion: Equatable {
        let artifactId, versionId, producerId: String
        let completedOrder: Int

        func validate() throws {
            try ProductWire.require([artifactId, versionId, producerId].allSatisfy(ProductWire.identifier)
                                    && completedOrder > 0)
        }
    }

    struct Provenance {
        let snapshot: Snapshot
        let lineageId: String
        let inputs: [ArtifactVersion]
        let startedOrder: Int
        let report: ArtifactVersion

        // Multiple outputs from one producer share its completion. A parallel producer
        // must not be dropped merely because another one completed later.
        fileprivate func checkedInputs() throws -> [String: ArtifactVersion] {
            try ProductWire.bound(inputs.count <= 1024)
            try ProductWire.require(ProductWire.identifier(lineageId) && startedOrder > 0)
            try report.validate()
            try ProductWire.require(startedOrder < report.completedOrder)
            guard !inputs.isEmpty else { throw ProductFailure.uncertain }
            var byId: [String: ArtifactVersion] = [:]
            var completions: [String: Int] = [:]
            for input in inputs {
                try input.validate()
                try ProductWire.require(input.producerId != report.producerId
                                        && input.artifactId != report.artifactId
                                        && byId[input.artifactId] == nil)
                if let order = completions[input.producerId] {
                    try ProductWire.require(order == input.completedOrder)
                }
                completions[input.producerId] = input.completedOrder
                byId[input.artifactId] = input
            }
            return byId
        }
    }

    // Supply nil for incomplete evidence. The host independently resolves the current
    // authorized inputs and report. A match says nothing about the report's verdict.
    static func verifyProvenance(_ recorded: Provenance?, current: Provenance?) throws {
        guard let recorded, let current else { throw ProductFailure.uncertain }
        try recorded.snapshot.validate()
        try recorded.snapshot.check(current.snapshot)
        let checked = try recorded.checkedInputs()
        let required = try current.checkedInputs()
        guard recorded.lineageId == current.lineageId, recorded.report == current.report,
              recorded.startedOrder == current.startedOrder, checked == required,
              recorded.inputs.allSatisfy({ $0.completedOrder < recorded.startedOrder })
        else { throw ProductFailure.stale }
    }

    // The host must read current authority outside the transaction that supplied the edges.
    // These are separate v1 calls, never an automatic continuation of a partial reply.
    static func collect(_ header: Input, visibleEdges: [Edge], maxPages: Int, maxVisits: Int,
                        snapshot: Snapshot, currentSnapshot: () throws -> Snapshot,
                        query: (Input) throws -> Output) throws -> [Binding] {
        try validateInput(header)
        try snapshot.validate(for: header)
        try ProductWire.require(header.edges.isEmpty && header.coverage == "complete" && header.maxDepth == 2)
        try ProductWire.bound(visibleEdges.count <= 16_384 && (1...256).contains(maxPages)
                              && (1...32_768).contains(maxVisits) && header.maxEdges >= 2)
        for edge in visibleEdges {
            try edge.validate()
            guard edge.visible else { throw ProductFailure.denied }
        }
        let index = try visibleIndex(header, edges: visibleEdges, rootBudget: visibleEdges.count)
        // Reserve the whole plan before any calls. Charge repeated parents, even on split pages.
        var pages: [[Int]] = [[]]
        var targets = Set<String>()
        var children = 0
        var remaining = maxVisits
        for i in index.roots.reversed() {
            let parent = visibleEdges[i]
            let rows = parent.relation == "thread" && current(parent, header)
                ? index.children[parent.target] ?? [] : []
            var start = 0
            repeat {
                let end = min(rows.count, start + min(header.limit, header.maxEdges - 1))
                let count = end - start
                // Two parents of the same thread must not join each other's child slices.
                if targets.contains(parent.target) || children + count > header.limit
                    || pages[pages.count - 1].count + 1 + count > min(128, header.maxEdges) {
                    try ProductWire.bound(pages.count < maxPages)
                    pages.append([])
                    targets.removeAll(keepingCapacity: true)
                    children = 0
                }
                remaining -= 1 + count
                try ProductWire.bound(remaining >= 0)
                targets.insert(parent.target)
                pages[pages.count - 1].append(i)
                pages[pages.count - 1].append(contentsOf: rows[start..<end])
                children += count
                start = end
            } while start < rows.count
        }
        var result: [Binding] = []
        for page in pages {
            var input = header
            input.edges = page.map { visibleEdges[$0] }
            try snapshot.check(currentSnapshot())
            let output = try query(input)
            try output.validate()
            try verify(output, for: input)
            try ProductWire.require(output.coverage == "complete")
            result.append(contentsOf: output.bindings)
        }
        try snapshot.check(currentSnapshot())
        return result
    }

    private static func visibleIndex(_ input: Input) throws -> Index {
        try visibleIndex(input, edges: input.edges, rootBudget: input.maxEdges)
    }

    private static func visibleIndex(_ input: Input, edges: [Edge], rootBudget: Int) throws -> Index {
        var index = Index()
        var ids = Set<String>(minimumCapacity: edges.count)
        var hasOtherSource = false
        for (i, edge) in edges.enumerated() {
            try ProductWire.require(ids.insert(edge.id).inserted)
            if let end = edge.validTo { try ProductWire.require(edge.validFrom < end) }
            if let end = edge.knownTo { try ProductWire.require(edge.knownFrom < end) }
            guard edge.visible else { continue }
            if edge.source == input.startId { index.roots.append(i) }
            else { hasOtherSource = true }
        }
        // A walk observes order only within a source. Keep offsets into this immutable snapshot.
        index.roots.sort { edges[$0].id < edges[$1].id }
        guard hasOtherSource, input.maxDepth == 2, index.roots.count <= rootBudget else { return index }

        // Either observation may activate a parent. At the exact budget, even one child
        // distinguishes edge_limit from completion, including a child that fails its predicate.
        for i in index.roots where edges[i].relation == "thread" && edges[i].target != input.startId {
            index.children[edges[i].target] = []
        }
        for (i, edge) in edges.enumerated() where edge.visible {
            index.children[edge.source]?.append(i)
        }
        for source in index.children.keys {
            index.children[source]?.sort { edges[$0].id < edges[$1].id }
        }
        return index
    }

    private static func walk(_ input: Input, index: Index) -> Output {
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
        var parents: [Int] = []
        for i in index.roots {
            guard visits < input.maxEdges else { return partial("edge_limit") }
            visits += 1
            let edge = input.edges[i]
            guard edge.relation == "thread", current(edge, input) else { continue }
            guard input.maxDepth == 2 else { return partial("depth") }
            if !index.children.isEmpty { parents.append(i) }
        }
        for i in parents.reversed() {
            let parent = input.edges[i]
            for j in index.children[parent.target] ?? [] {
                guard visits < input.maxEdges else { return partial("edge_limit") }
                visits += 1
                let edge = input.edges[j]
                guard edge.relation == "document", current(edge, input) else { continue }
                guard result.bindings.count < input.limit else { return partial("result_limit") }
                result.bindings.append(Binding(targetId: edge.target, edgeIds: [parent.id, edge.id],
                                               evidenceRefs: [parent.evidenceRef, edge.evidenceRef]))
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
