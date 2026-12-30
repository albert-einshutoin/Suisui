import Foundation

public struct ProjectMemoryCandidate: Equatable, Sendable {
    public var name: String
    public var body: String
    public var triggers: [String]
}

public struct ProjectMemoryCandidateExtractor: Sendable {
    public init() {}

    public func extractCandidates(
        completedProject: ProjectRecord,
        tasks: [TaskRecord],
        artifactTemplates: [String]
    ) -> [ProjectMemoryCandidate] {
        guard completedProject.status == "completed" else {
            return []
        }

        let completedTasks = tasks
            .filter { $0.status == "completed" }
            .map(\.title)
            .joined(separator: ", ")
        let body = """
        Project: \(completedProject.title)
        Priority: \(completedProject.priority ?? "none")
        Tags: \(completedProject.tags.joined(separator: ", "))
        Completed tasks: \(completedTasks)
        Artifact templates: \(artifactTemplates.joined(separator: ", "))
        Source command: \(completedProject.sourceCommand ?? "none")
        """
        return [
            ProjectMemoryCandidate(
                name: "Project memory: \(completedProject.title)",
                body: DeveloperSecretRedactor().redact(body).text,
                triggers: completedProject.tags + artifactTemplates
            )
        ]
    }
}

public struct ProjectMemoryApproval: Equatable, Sendable {
    public var candidate: ProjectMemoryCandidate
    public var isApproved: Bool

    public init(candidate: ProjectMemoryCandidate, isApproved: Bool) {
        self.candidate = candidate
        self.isApproved = isApproved
    }
}

public struct ProjectMemoryService: Sendable {
    private let frameStore: SQLiteKnowledgeFrameStore

    public init(frameStore: SQLiteKnowledgeFrameStore) {
        self.frameStore = frameStore
    }

    public func save(candidates: [ProjectMemoryApproval]) throws {
        for approval in candidates where approval.isApproved {
            _ = try frameStore.create(
                name: approval.candidate.name,
                body: approval.candidate.body,
                triggers: approval.candidate.triggers
            )
        }
    }
}
