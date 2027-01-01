import Darwin
import Foundation

extension ProjectBoardViewModel {
    package func wasArtifactLinkedYesterday(projectID: Int64, artifact: ProjectBoardArtifact) async throws -> Bool {
        func stillSelected() -> Bool {
            guard selectedProjectID == projectID, let project = selectedProject, project.id == projectID else {
                return false
            }
            return project.hasWorkspaceBookmark && !project.isArchived && project.artifacts.contains(artifact)
        }
        guard stillSelected(), let board = store as? SQLiteProjectBoardStore else {
            throw ProductFailure.denied
        }
        let result = try await board.checkArtifactLink(projectID: projectID, artifact: artifact)
        try Task.checkCancellation()
        // A folder can be replaced while this task waits to resume on the main actor.
        guard stillSelected(), try board.artifactLink(projectID: projectID, artifact: artifact) == result.grant else {
            throw ProductFailure.stale
        }
        return result.linked
    }
}

extension SQLiteProjectBoardStore {
    // Resolve the security-scoped bookmark off the UI thread and release it on the same read.
    fileprivate nonisolated func checkArtifactLink(projectID: Int64, artifact: ProjectBoardArtifact) async throws
        -> (linked: Bool, grant: SQLiteMaterializedRow) {
        try artifactLinkHistory(projectID: projectID, artifact: artifact)
    }

    /// Compare the registration of this link, never the historical contents or delivery of a file.
    func artifactLinkHistory(
        projectID: Int64, artifact: ProjectBoardArtifact, using host: MeetingReview = MeetingReview(),
        resolver: any ProjectWorkspaceBookmarkResolving = SecurityScopedProjectWorkspaceBookmarkResolver()
    ) throws -> (linked: Bool, grant: SQLiteMaterializedRow) {
        let original = try artifactLink(projectID: projectID, artifact: artifact)
        let registered = try original.string("registered")
        let now = Date()
        let current = now.ISO8601Format()
        guard ProductWire.utc(registered), registered <= current else { throw ProductFailure.stale }
        // Per-read handles keep paths, bookmark bytes and file names out of the product boundary.
        let context = ProductContext(requestId: UUID().uuidString, scopeRef: "project-\(projectID)",
                                     workId: "link-\(artifact.id)", revision: UUID().uuidString)
        let edges = [
            EvidenceQuery.Edge(id: "registration", source: context.workId, target: "record", relation: "thread",
                               evidenceRef: context.workId, visible: true, validFrom: registered, knownFrom: registered),
            EvidenceQuery.Edge(id: "attachment", source: "record", target: "document", relation: "document",
                               evidenceRef: context.workId, visible: true, validFrom: registered, knownFrom: registered)
        ]
        let query = EvidenceQuery.Input(pattern: "request_documents", startId: context.workId,
                                        sourceRevision: context.revision, validAt: current, knownAt: current,
                                        coverage: "complete", maxDepth: 2, maxEdges: 2, limit: 1, edges: edges)
        let earlier = now.addingTimeInterval(-86_400).ISO8601Format()
        let result = try host.compareEvidence(query, context: context, knownAt: earlier) { projected in
            let fresh = try self.artifactLink(projectID: projectID, artifact: artifact)
            guard projected == edges, fresh == original else { throw ProductFailure.stale }
            let workspace = try fresh.string("workspace_path")
            guard let bookmark = Data(base64Encoded: try fresh.string("workspace_bookmark")) else {
                throw ProductFailure.denied
            }
            let project = ProjectRecord(id: projectID, title: "", status: try fresh.string("status"),
                                        workspacePath: workspace, workspaceBookmarkData: bookmark)
            let scope = try ProjectWorkspaceScope(project: project, bookmarkResolver: resolver, requireBookmark: true)
            try withExtendedLifetime(scope) {
                let path = artifact.expectedPath
                let prefix = scope.rootURL.path + "/"
                guard !path.utf8.contains(0), path.utf8.starts(with: prefix.utf8) else { throw ProductFailure.denied }
                // POSIX separates bytes. A combining mark may join "/" into one Swift Character.
                let components = path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).dropFirst()
                guard let leaf = components.last, !components.contains(where: {
                    $0.isEmpty || $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8)
                }) else {
                    throw ProductFailure.denied
                }
                // Pin the parent without following *any* symlink, including one swapped in during lookup.
                let parent = String(decoding: path.utf8[..<leaf.startIndex], as: UTF8.self)
                let filename = String(decoding: leaf, as: UTF8.self)
                let directory = Darwin.open(parent, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
                guard directory >= 0 else { throw ProductFailure.denied }
                defer { Darwin.close(directory) }
                var metadata = stat()
                guard fstatat(directory, filename, &metadata, AT_SYMLINK_NOFOLLOW) == 0,
                      metadata.st_mode & S_IFMT == S_IFREG,
                      faccessat(directory, filename, R_OK, AT_SYMLINK_NOFOLLOW) == 0 else {
                    throw ProductFailure.denied
                }
            }
            guard try self.artifactLink(projectID: projectID, artifact: artifact) == original else {
                throw ProductFailure.stale
            }
            return context
        }
        guard result.current.coverage == "complete", result.previous.coverage == "complete",
              result.current.bindings.count == 1 else { throw ProductFailure.stale }
        return (!result.previous.bindings.isEmpty, original)
    }
}
