import Foundation

enum EvidenceQuery: ProductKernel {
    private static func active(_ edge: Edge, validAt: String, knownAt: String) -> Bool {
        edge.validFrom <= validAt && (edge.validTo.map { validAt < $0 } ?? true)
            && edge.knownFrom <= knownAt && (edge.knownTo.map { knownAt < $0 } ?? true)
    }

    private static func current(_ edge: Edge, _ input: Input) -> Bool {
        active(edge, validAt: input.validAt, knownAt: input.knownAt)
            && edge.target != input.startId && edge.target != edge.source
    }

    static func evaluate(_ input: Input) throws -> Output {
        try walk(input, index: visibleIndex(input), edges: input.edges)
    }

    // The host fixes the required IDs before projecting the currently authorized graph.
    // A negative result does not distinguish missing, hidden or incomplete evidence.
    static func covers(_ input: Input, required: [String]) throws -> Bool {
        try validateInput(input)
        try ProductWire.bound(required.count <= 1024)
        try ProductWire.require(!required.isEmpty && required.allSatisfy(ProductWire.identifier))
        let targets = Set(required)
        try ProductWire.require(targets.count == required.count)

        let output = try evaluate(input)
        try output.validate()
        return output.coverage == "complete" && targets.isSubset(of: output.bindings.map(\.targetId))
    }

    // The host reads the current source revision independently of any saved projection.
    static func covers(_ input: Input, required: [String], currentRevision: String) throws -> Bool {
        try ProductWire.require(ProductWire.identifier(currentRevision))
        // A mismatch must not mask invalid history or malformed requirements.
        return try covers(input, required: required) && input.sourceRevision == currentRevision
    }

    // A single host-authorized snapshot. Only observation time may vary within this call.
    static func evaluatePair(_ input: Input, knownAt second: String) throws -> (Output, Output) {
        try pair(input, validAt: input.validAt, knownAt: second)
    }

    private static func pair(_ input: Input, validAt: String, knownAt: String) throws -> (Output, Output) {
        try validateInput(input)
        try ProductWire.require((validAt == input.validAt || ProductWire.utc(validAt)) && ProductWire.utc(knownAt))
        let index = try visibleIndex(input)
        var other = input
        other.validAt = validAt
        other.knownAt = knownAt
        let first = walk(input, index: index, edges: input.edges)
        let last = walk(other, index: index, edges: input.edges)
        try first.validate()
        try last.validate()
        return (first, last)
    }

    struct Changes: Equatable {
        let removed, added: [Binding]

        var affectedTargets: [String] {
            Set((removed + added).map(\.targetId)).sorted()
        }
    }

    // Compare the two authorized cuts of one history. A missing path is not a deletion event.
    static func changes(_ input: Input, validAt: String, knownAt: String, snapshot: Snapshot,
                        currentSnapshot: () throws -> Snapshot) throws -> Changes {
        try snapshot.validate(for: input)
        return try snapshot.read(currentSnapshot) {
            let (before, after) = try pair(input, validAt: validAt, knownAt: knownAt)
            guard before.coverage == "complete", after.coverage == "complete" else {
                throw ProductFailure.uncertain
            }
            // At most 64 bindings per side. Keep the evidence identity and order of each side.
            return Changes(removed: before.bindings.filter { !after.bindings.contains($0) },
                           added: after.bindings.filter { !before.bindings.contains($0) })
        }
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

        // A traversal failure such as a budget overrun can also disclose the old projection.
        fileprivate func read<T>(_ current: () throws -> Snapshot, _ body: () throws -> T) throws -> T {
            try check(current())
            let result = Result { try body() }
            try check(current())
            return try result.get()
        }
    }

    struct DecisionVersion: Hashable {
        let id, version: String

        fileprivate func validate() throws {
            try ProductWire.require(ProductWire.identifier(id) && ProductWire.identifier(version))
        }
    }

    struct DecisionRecord {
        let key: DecisionVersion
        let supersedes, dependsOn: [DecisionVersion]
        let visible: Bool
    }

    struct DecisionImpact: Equatable {
        let replacements, affected: [DecisionVersion]

        // A structural candidate only. Never resolve a fork by discarding an affected head.
        var soleUnaffectedReplacement: DecisionVersion? {
            guard replacements.count == 1, let only = replacements.first, !affected.contains(only) else {
                return nil
            }
            return only
        }
    }

    private struct DecisionIndex {
        var newer: [DecisionVersion: [DecisionVersion]] = [:]
        var dependents: [DecisionVersion: [DecisionVersion]] = [:]
        var pending: [DecisionVersion: Int] = [:]
        var rechecks: Set<DecisionVersion>

        init(_ records: [DecisionRecord], invalid: Set<DecisionVersion>, maxEdges: Int) throws {
            try ProductWire.bound(records.count <= 1024 && invalid.count <= 1024 && (1...4096).contains(maxEdges))
            for key in invalid { try key.validate() }
            // Keep host-supplied invalid keys even if the corresponding row is absent.
            rechecks = invalid
            var capacity = 4096
            var budget = maxEdges
            for row in records {
                try ProductWire.bound(row.supersedes.count <= capacity)
                capacity -= row.supersedes.count
                try ProductWire.bound(row.dependsOn.count <= capacity)
                capacity -= row.dependsOn.count
                try row.key.validate()
                for parents in [row.supersedes, row.dependsOn] {
                    for parent in parents { try parent.validate() }
                    try ProductWire.require(Set(parents).count == parents.count)
                }
                guard row.visible else { continue }
                let count = row.supersedes.count + row.dependsOn.count
                try ProductWire.bound(count <= budget)
                budget -= count
                try ProductWire.require(pending[row.key] == nil)
                pending[row.key] = count
                for parent in row.supersedes { newer[parent, default: []].append(row.key) }
                for parent in row.dependsOn { dependents[parent, default: []].append(row.key) }
            }

            // Only nodes with a complete, acyclic ancestry drain to zero. An unresolved
            // component elsewhere must not silence a valid branch or select a winner.
            var ready = pending.compactMap { $0.value == 0 ? $0.key : nil }
            while let key = ready.popLast() {
                // All parents have settled. Expiry propagates only through dependency.
                for (children, inherit) in [(newer[key], false), (dependents[key], rechecks.contains(key))] {
                    for child in children ?? [] {
                        if inherit { rechecks.insert(child) }
                        pending[child, default: 0] -= 1
                        if pending[child] == 0 { ready.append(child) }
                    }
                }
            }
        }

        func impact(of origin: DecisionVersion) throws -> DecisionImpact {
            func descendants(_ links: [DecisionVersion: [DecisionVersion]], leavesOnly: Bool) throws -> [DecisionVersion] {
                var seen: Set<DecisionVersion> = [origin]
                var stack = [origin]
                var result: [DecisionVersion] = []
                while let key = stack.popLast() {
                    guard pending[key] == 0 else { throw ProductFailure.uncertain }
                    if key != origin && (!leavesOnly || links[key] == nil) { result.append(key) }
                    for child in links[key] ?? [] where seen.insert(child).inserted { stack.append(child) }
                }
                return result.sorted { ($0.id, $0.version) < ($1.id, $1.version) }
            }

            return try DecisionImpact(replacements: descendants(newer, leavesOnly: true),
                                      affected: descendants(dependents, leavesOnly: false))
        }
    }

    private static func readDecisions<T>(_ records: [DecisionRecord], origin: DecisionVersion? = nil,
                                         invalid: Set<DecisionVersion> = [], sourceRevision: String,
                                         complete: Bool, maxEdges: Int, snapshot: Snapshot,
                                         currentSnapshot: () throws -> Snapshot,
                                         answer: (DecisionIndex) throws -> T) throws -> T {
        try snapshot.validate()
        try origin?.validate()
        try ProductWire.require(ProductWire.identifier(sourceRevision))
        if let origin, origin.id != snapshot.startId { throw ProductFailure.denied }
        guard sourceRevision == snapshot.sourceRevision else { throw ProductFailure.stale }
        return try snapshot.read(currentSnapshot) {
            guard complete else { throw ProductFailure.uncertain }
            return try answer(DecisionIndex(records, invalid: invalid, maxEdges: maxEdges))
        }
    }

    static func decisionImpact(of origin: DecisionVersion, in records: [DecisionRecord],
                               sourceRevision: String, complete: Bool, maxEdges: Int,
                               snapshot: Snapshot, currentSnapshot: () throws -> Snapshot) throws -> DecisionImpact {
        try readDecisions(records, origin: origin, sourceRevision: sourceRevision, complete: complete,
                          maxEdges: maxEdges, snapshot: snapshot, currentSnapshot: currentSnapshot) {
            try $0.impact(of: origin)
        }
    }

    // startId identifies the authorized collection, not one of its decisions.
    static func decisionRechecks(in records: [DecisionRecord], invalid: Set<DecisionVersion>,
                                 sourceRevision: String, complete: Bool, maxEdges: Int,
                                 snapshot: Snapshot, currentSnapshot: () throws -> Snapshot) throws -> Set<DecisionVersion> {
        try readDecisions(records, invalid: invalid, sourceRevision: sourceRevision, complete: complete,
                          maxEdges: maxEdges, snapshot: snapshot, currentSnapshot: currentSnapshot) { index in
            var result = index.rechecks
            for (key, count) in index.pending where count > 0 { result.insert(key) }
            return result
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

    // Bind both records to the host-authorized work and recheck authority even on failure.
    static func verifyProvenance(_ recorded: Provenance?, current: Provenance?, snapshot: Snapshot,
                                 currentSnapshot: () throws -> Snapshot) throws {
        try snapshot.validate()
        try snapshot.read(currentSnapshot) {
            guard let recorded, let current else { throw ProductFailure.uncertain }
            try snapshot.check(recorded.snapshot)
            try snapshot.check(current.snapshot)
            try verifyProvenance(recorded, current: current)
        }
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

    // Local, immutable projection. The host owns the source and retires the whole index on
    // any version or authority change. A reverse projection needs its own authorized root.
    struct PathIndex: Sendable {
        enum Direction: Sendable { case forward, reverse }

        struct Path: Equatable, Sendable {
            let nodes, edgeIds, evidenceRefs: [String]
        }

        private let snapshot: Snapshot
        private let direction: Direction
        private let edges: [Edge]
        private let links: [String: [Int]]

        init(_ header: Input, edges: [Edge], direction: Direction, snapshot: Snapshot,
             currentSnapshot: () throws -> Snapshot) throws {
            try validateHeader(header, snapshot)
            // Leave room for correction history on top of one million rows.
            try ProductWire.bound(edges.count <= 1_048_576)
            let (visible, adjacency) = try snapshot.read(currentSnapshot) {
                let visible = try Self.projection(edges)
                var adjacency: [String: [Int]] = [:]
                for (i, edge) in visible.enumerated() {
                    let key = direction == .forward ? edge.source : edge.target
                    adjacency[key, default: []].append(i)
                }
                for key in adjacency.keys {
                    adjacency[key]?.sort { visible[$0].id < visible[$1].id }
                }
                return (visible, adjacency)
            }
            self.snapshot = snapshot
            self.direction = direction
            self.edges = visible
            self.links = adjacency
        }

        private static func projection(_ edges: [Edge]) throws -> [Edge] {
            var ids = Set<String>(minimumCapacity: edges.count)
            var allVisible = true
            for edge in edges {
                try edge.validate()
                try validateHistoryEdge(edge, ids: &ids)
                if !edge.visible { allVisible = false }
            }
            // Share the caller's immutable storage only when there is nothing to redact.
            return allVisible ? edges : edges.filter(\.visible)
        }

        // The wire still accepts only a bounded v1 input. Larger projections stay in memory.
        func documents(_ header: Input, currentSnapshot: () throws -> Snapshot) throws -> Output {
            try validateHeader(header, snapshot)
            guard direction == .forward else { throw ProductFailure.unsupported }
            return try snapshot.read(currentSnapshot) {
                let index = Index(roots: links[header.startId] ?? [], children: links)
                let result = walk(header, index: index, edges: edges)
                try result.validate()
                return result
            }
        }

        // Unit-cost directed BFS. One canonical shortest witness per node, not all v1 paths.
        // A nil destination requests all reachable nodes within the depth bound.
        func paths(to destination: String? = nil, validAt: String, knownAt: String,
                   maxDepth: Int, maxVisits: Int, limit: Int,
                   currentSnapshot: () throws -> Snapshot) throws -> [Path] {
            try ProductWire.require(ProductWire.utc(validAt) && ProductWire.utc(knownAt))
            if let destination { try ProductWire.require(ProductWire.identifier(destination)) }
            try ProductWire.bound((1...4).contains(maxDepth) && (1...10_000).contains(maxVisits)
                                  && (1...100).contains(limit))
            return try snapshot.read(currentSnapshot) {
                try search(to: destination, validAt: validAt, knownAt: knownAt,
                           maxDepth: maxDepth, maxVisits: maxVisits, limit: limit)
            }
        }

        private func search(to destination: String?, validAt: String, knownAt: String,
                            maxDepth: Int, maxVisits: Int, limit: Int) throws -> [Path] {
            let start = snapshot.startId
            var seen: Set<String> = [start]
            var queue = [Path(nodes: [start], edgeIds: [], evidenceRefs: [])]
            if destination == start { return queue }
            var remaining = maxVisits
            var cursor = 0
            while cursor < queue.count {
                let path = queue[cursor]
                let node = path.nodes[path.edgeIds.count]
                cursor += 1
                guard path.edgeIds.count < maxDepth else { continue }
                for i in links[node] ?? [] {
                    guard remaining > 0 else { throw ProductFailure.limit }
                    remaining -= 1
                    let edge = edges[i]
                    guard active(edge, validAt: validAt, knownAt: knownAt) else { continue }
                    let next = direction == .forward ? edge.target : edge.source
                    guard seen.insert(next).inserted else { continue }
                    if destination == nil && queue.count > limit { throw ProductFailure.limit }
                    let witness = Path(nodes: path.nodes + [next], edgeIds: path.edgeIds + [edge.id],
                                       evidenceRefs: path.evidenceRefs + [edge.evidenceRef])
                    if destination == next { return [witness] }
                    queue.append(witness)
                }
            }
            return destination == nil ? Array(queue.dropFirst()) : []
        }
    }

    private static func validateHeader(_ header: Input, _ snapshot: Snapshot) throws {
        try validateInput(header)
        try snapshot.validate(for: header)
        try ProductWire.require(header.edges.isEmpty)
        guard header.coverage == "complete" else { throw ProductFailure.uncertain }
    }

    private static func visibleIndex(_ input: Input) throws -> Index {
        try visibleIndex(input, edges: input.edges, rootBudget: input.maxEdges)
    }

    private static func validateHistoryEdge(_ edge: Edge, ids: inout Set<String>) throws {
        try ProductWire.require(ids.insert(edge.id).inserted)
        if let end = edge.validTo { try ProductWire.require(edge.validFrom < end) }
        if let end = edge.knownTo { try ProductWire.require(edge.knownFrom < end) }
    }

    private static func visibleIndex(_ input: Input, edges: [Edge], rootBudget: Int) throws -> Index {
        var index = Index()
        var ids = Set<String>(minimumCapacity: edges.count)
        var hasOtherSource = false
        for (i, edge) in edges.enumerated() {
            try validateHistoryEdge(edge, ids: &ids)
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

    private static func walk(_ input: Input, index: Index, edges: [Edge]) -> Output {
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
            let edge = edges[i]
            guard edge.relation == "thread", current(edge, input) else { continue }
            guard input.maxDepth == 2 else { return partial("depth") }
            if !index.children.isEmpty { parents.append(i) }
        }
        for i in parents.reversed() {
            let parent = edges[i]
            for j in index.children[parent.target] ?? [] {
                guard visits < input.maxEdges else { return partial("edge_limit") }
                visits += 1
                let edge = edges[j]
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
