import Foundation

private struct ProjectBoardStoreIndexes {
    static let empty = ProjectBoardStoreIndexes(tasksByProjectID: [:], artifactsByProjectID: [:], milestonesByProjectID: [:])

    var tasksByProjectID: [Int64: [ProjectBoardTask]]
    var artifactsByProjectID: [Int64: [ProjectBoardArtifact]]
    var milestonesByProjectID: [Int64: [ProjectBoardMilestone]]

    init(
        tasksByProjectID: [Int64: [ProjectBoardTask]],
        artifactsByProjectID: [Int64: [ProjectBoardArtifact]],
        milestonesByProjectID: [Int64: [ProjectBoardMilestone]]
    ) {
        self.tasksByProjectID = tasksByProjectID
        self.artifactsByProjectID = artifactsByProjectID
        self.milestonesByProjectID = milestonesByProjectID
    }

    init(boardData: (
        projects: [ProjectRecord],
        tasks: [ProjectBoardTask],
        artifacts: [ProjectBoardArtifact],
        milestones: [ProjectBoardMilestone]
    )) {
        tasksByProjectID = Dictionary(grouping: boardData.tasks, by: \.projectID)
        milestonesByProjectID = Dictionary(grouping: boardData.milestones, by: \.projectID)

        let projectIDByTaskID = Dictionary(uniqueKeysWithValues: boardData.tasks.map { ($0.id, $0.projectID) })
        let artifactsByDeclaredProject = Dictionary(grouping: boardData.artifacts, by: \.projectID)
        var artifactsByProjectID: [Int64: [ProjectBoardArtifact]] = [:]
        for (projectID, artifacts) in artifactsByDeclaredProject {
            guard let projectID else {
                continue
            }
            artifactsByProjectID[projectID, default: []].append(contentsOf: artifacts)
        }
        for artifact in boardData.artifacts {
            guard let taskID = artifact.taskID,
                  let projectID = projectIDByTaskID[taskID],
                  artifact.projectID != projectID else {
                continue
            }
            artifactsByProjectID[projectID, default: []].append(artifact)
        }

        // Grouping once keeps board load linear as local projects grow; per-project
        // filter scans used to repeat the full task/artifact/milestone arrays.
        self.artifactsByProjectID = artifactsByProjectID
    }
}

public final class SQLiteProjectBoardStore: ProjectBoardStore, @unchecked Sendable {
    let connection: SQLiteConnection
    private let projectStore: SQLiteProjectStore
    private let taskStore: SQLiteTaskStore
    private let artifactStore: SQLiteArtifactStore
    private let milestoneStore: SQLiteProjectMilestoneStore
    private let auditLogger: (any AuditLogger)?

    public init(connection: SQLiteConnection, auditLogger: (any AuditLogger)? = nil) {
        self.connection = connection
        self.projectStore = SQLiteProjectStore(connection: connection)
        self.taskStore = SQLiteTaskStore(connection: connection)
        self.artifactStore = SQLiteArtifactStore(connection: connection)
        self.milestoneStore = SQLiteProjectMilestoneStore(connection: connection)
        self.auditLogger = auditLogger ?? RedactingAuditLogger(base: SQLiteAuditLogger(connection: connection))
    }

    public convenience init(
        path: String,
        migrations: [DatabaseMigration] = CoreMigrations.current,
        auditLogger: (any AuditLogger)? = nil
    ) throws {
        let connection = try SQLiteConnection(path: path)
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: migrations)
        self.init(connection: connection, auditLogger: auditLogger)
    }

    public func loadSnapshot() throws -> ProjectBoardSnapshot {
        try loadSnapshot(includeArchived: false)
    }

    public func loadSnapshot(includeArchived: Bool) throws -> ProjectBoardSnapshot {
        let boardData = try loadBoardData(includeArchived: includeArchived)
        let indexes = ProjectBoardStoreIndexes(boardData: boardData)

        let boardProjects = boardData.projects.map {
            makeBoardProject(project: $0, indexes: indexes)
        }

        return ProjectBoardSnapshot(projects: boardProjects)
    }

    @discardableResult
    public func createProject(title: String) throws -> ProjectBoardProject {
        let normalizedTitle = try normalizedProjectTitle(title)
        let record = try projectStore.create(title: normalizedTitle, tags: ["local"], sourceCommand: "app.project-board")
        return makeBoardProject(project: record)
    }

    @discardableResult
    public func updateProject(id: Int64, title: String) throws -> ProjectBoardProject {
        let normalizedTitle = try normalizedProjectTitle(title)
        let record = try projectStore.updateTitleForProjectBoard(id: id, title: normalizedTitle)
        let boardData = try loadBoardData(includeArchived: true)
        return makeBoardProject(project: record, indexes: ProjectBoardStoreIndexes(boardData: boardData))
    }

    @discardableResult
    public func completeProject(id: Int64) throws -> ProjectBoardProject {
        let record = try projectStore.completeForProjectBoard(id: id, taskStore: taskStore)
        let boardData = try loadBoardData(includeArchived: true)
        return makeBoardProject(project: record, indexes: ProjectBoardStoreIndexes(boardData: boardData))
    }

    @discardableResult
    public func archiveProject(id: Int64) throws -> ProjectBoardProject {
        let record = try projectStore.updateStatusForProjectBoard(id: id, status: "archived")
        let boardData = try loadBoardData(includeArchived: true)
        return makeBoardProject(project: record, indexes: ProjectBoardStoreIndexes(boardData: boardData))
    }

    @discardableResult
    public func restoreProject(id: Int64) throws -> ProjectBoardProject {
        let record = try projectStore.updateStatusForProjectBoard(id: id, status: "active")
        let boardData = try loadBoardData(includeArchived: true)
        return makeBoardProject(project: record, indexes: ProjectBoardStoreIndexes(boardData: boardData))
    }

    @discardableResult
    public func setProjectWorkspacePath(id: Int64, path: String?, bookmarkData: Data? = nil) throws -> ProjectBoardProject {
        let workspacePath = try normalizedWorkspacePath(path)
        let workspaceBookmarkData: NullableFieldUpdate<Data>
        if workspacePath == nil {
            workspaceBookmarkData = .clear
        } else if let bookmarkData, !bookmarkData.isEmpty {
            workspaceBookmarkData = .set(bookmarkData)
        } else {
            throw ProjectBoardStoreError.missingWorkspaceBookmark
        }
        let record = try projectStore.updateFields(
            id: id,
            workspacePath: workspacePath.map { .set($0) } ?? .clear,
            // Security-scoped bookmarks are local-only permission material. Keeping
            // them in SQLite, not the UI snapshot, lets Suisui restore access later
            // without syncing or displaying raw bookmark bytes.
            workspaceBookmarkData: workspaceBookmarkData
        )
        let boardData = try loadBoardData(includeArchived: true)
        return makeBoardProject(project: record, indexes: ProjectBoardStoreIndexes(boardData: boardData))
    }

    public func deleteProject(id: Int64) throws {
        try projectStore.deleteForProjectBoard(id: id)
    }

    @discardableResult
    public func createTask(_ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        let normalized = try normalizedDraft(draft)
        try prepareProjectForTaskMutation(projectID: normalized.projectID, taskStatus: normalized.status)
        let record = try taskStore.create(
            title: normalized.title,
            projectID: normalized.projectID,
            dueAt: normalized.dueAt,
            priority: normalized.priority.rawValue,
            sourceCommand: "app.project-board",
            status: normalized.status.rawValue,
            detail: normalized.detail,
            recurrence: normalized.recurrence
        )
        return try makeBoardTask(record).requiredTask()
    }

    public func loadInboxTriageRecords(taskIDs: Set<Int64>) throws -> [Int64: InboxTriageRecord] {
        guard !taskIDs.isEmpty else {
            return [:]
        }

        let sortedTaskIDs = taskIDs.sorted()
        let placeholders = Array(repeating: "?", count: sortedTaskIDs.count).joined(separator: ", ")
        let rows = try connection.queryRows(
            """
            SELECT task_id, disposition, review_at, updated_at
            FROM inbox_triage_records
            WHERE task_id IN (\(placeholders));
            """,
            parameters: sortedTaskIDs.map(SQLiteValue.integer)
        )
        return try Dictionary(uniqueKeysWithValues: rows.map { row in
            let record = try inboxTriageRecord(from: row)
            return (record.taskID, record)
        })
    }

    @discardableResult
    public func createInboxTask(_ draft: InboxTaskDraft) throws -> ProjectBoardTask {
        let normalizedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }

        let dueAt = draft.dueAt?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try connection.transaction {
            let inbox = try ensureActiveInboxProject()
            // Quick capture writes through TaskStore directly, so preserve the
            // same completed-project reactivation invariant as createTask.
            try prepareProjectForTaskMutation(projectID: inbox.id, taskStatus: .backlog)
            let record = try taskStore.create(
                title: normalizedTitle,
                projectID: inbox.id,
                dueAt: dueAt?.isEmpty == true ? nil : dueAt,
                priority: draft.priority.rawValue,
                sourceCommand: "app.project-board.inbox",
                status: ProjectTaskStatus.backlog.rawValue,
                detail: draft.detail.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            let task = try makeBoardTask(record).requiredTask()
            try upsertInboxTriageRecord(
                taskID: task.id,
                disposition: .unprocessed,
                reviewAt: nil,
                updatedAt: triageTimestamp()
            )
            return task
        }
    }

    @discardableResult
    public func performInboxTriage(
        taskID: Int64,
        action: InboxTriageAction,
        referenceDate: Date,
        calendar: Calendar
    ) throws -> InboxTriageMutation {
        try connection.transaction {
            let taskRecord = try taskStore.get(id: taskID)
            let fallbackInboxID = try ensureActiveInboxProject().id
            let originalTask = try makeBoardTask(
                taskRecord,
                fallbackProjectID: fallbackInboxID
            ).requiredTask()
            let originalRecord = try inboxTriageRecord(for: taskRecord)
            let updatedTask: ProjectBoardTask
            let createdProjectID: Int64?
            let disposition: InboxTriageDisposition
            let reviewAt: String?

            switch action {
            case .makeTask:
                updatedTask = originalTask
                createdProjectID = nil
                disposition = .task
                reviewAt = nil
            case .scheduleToday:
                let dueAt = ISO8601DateFormatter().string(from: referenceDate)
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(status: .planned, dueAt: .some(dueAt))
                )
                createdProjectID = nil
                disposition = .scheduled
                reviewAt = nil
            case .reviewLater:
                updatedTask = originalTask
                createdProjectID = nil
                disposition = .reviewLater
                reviewAt = ISO8601DateFormatter().string(
                    from: try InboxReviewClock.nextReviewDate(
                        after: referenceDate,
                        calendar: calendar
                    )
                )
            case .makeProject:
                let project = try createProject(title: originalTask.title)
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(
                        projectID: project.id,
                        status: .planned
                    )
                )
                createdProjectID = project.id
                disposition = .project
                reviewAt = nil
            case .moveToProject(let projectID):
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(projectID: projectID)
                )
                createdProjectID = nil
                disposition = .project
                reviewAt = nil
            case .complete:
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(status: .done)
                )
                createdProjectID = nil
                disposition = .task
                reviewAt = nil
            case .reopen:
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(status: .planned)
                )
                createdProjectID = nil
                disposition = .task
                reviewAt = nil
            }

            try upsertInboxTriageRecord(
                taskID: taskID,
                disposition: disposition,
                reviewAt: reviewAt,
                updatedAt: triageTimestamp()
            )
            return InboxTriageMutation(
                originalTask: originalTask,
                originalRecord: originalRecord,
                updatedTask: updatedTask,
                createdProjectID: createdProjectID
            )
        }
    }

    @discardableResult
    public func undoInboxTriage(_ mutation: InboxTriageMutation) throws -> ProjectBoardTask {
        try connection.transaction {
            // Classification Undo updates an existing task; delete Undo reaches
            // the same boundary after cascade removal and must recreate it.
            // Keeping both branches here makes task + triage restoration one
            // SQLite transaction while allowing the recreated task a new ID.
            let restoredTask = if try taskStore.exists(id: mutation.originalTask.id) {
                try applyTaskUndoSnapshot(mutation.originalTask)
            } else {
                try restoreTask(from: mutation.originalTask)
            }
            let restoredRecord = try InboxTriageRecord(
                taskID: restoredTask.id,
                disposition: mutation.originalRecord.disposition,
                reviewAt: mutation.originalRecord.reviewAt,
                updatedAt: mutation.originalRecord.updatedAt
            )
            try upsertInboxTriageRecord(restoredRecord)
            if let createdProjectID = mutation.createdProjectID {
                // Re-linking the Task first leaves the generated Project empty,
                // so deletion cannot orphan the restored Inbox Task.
                try connection.execute(
                    "DELETE FROM projects WHERE id = ? AND NOT EXISTS (SELECT 1 FROM tasks WHERE project_id = ?);",
                    parameters: [.integer(createdProjectID), .integer(createdProjectID)]
                )
            }
            return restoredTask
        }
    }

    @discardableResult
    public func updateTask(id: Int64, _ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        let normalized = try normalizedDraft(draft)
        try prepareProjectForTaskMutation(projectID: normalized.projectID, taskStatus: normalized.status)
        let current = try taskStore.get(id: id)
        // Completion-driven recurrence: only the transition into done routes
        // through completeAndRegenerate, so editing an already-done task never
        // regenerates a second copy of a recurring occurrence.
        let isCompletionTransition = normalized.status == .done
            && ProjectTaskStatus.normalized(current.status) != .done
        let record = try taskStore.updateFields(
            id: id,
            title: normalized.title,
            status: isCompletionTransition ? nil : normalized.status.rawValue,
            detail: normalized.detail.isEmpty ? .clear : .set(normalized.detail),
            dueAt: normalized.dueAt.map { .set($0) } ?? .clear,
            priority: .set(normalized.priority.rawValue),
            projectID: .set(normalized.projectID),
            recurrence: normalized.recurrence.map { .set($0) } ?? .clear
        )
        guard isCompletionTransition else {
            return try makeBoardTask(record).requiredTask()
        }
        let (completed, _) = try taskStore.completeAndRegenerate(id: id)
        return try makeBoardTask(completed).requiredTask()
    }

    @discardableResult
    public func moveTask(id: Int64, to status: ProjectTaskStatus) throws -> ProjectBoardTask {
        let current = try taskStore.get(id: id)
        let projectID = try current.projectID ?? ensureActiveInboxProject().id
        try prepareProjectForTaskMutation(projectID: projectID, taskStatus: status)
        if status == .done, ProjectTaskStatus.normalized(current.status) != .done {
            // Completion-driven recurrence: single-task board completions spawn
            // the next occurrence in the same task-store locked scope.
            if current.projectID != projectID {
                _ = try taskStore.updateFields(id: id, projectID: .set(projectID))
            }
            let (completed, _) = try taskStore.completeAndRegenerate(id: id)
            return try makeBoardTask(completed).requiredTask()
        }
        let record = try taskStore.update(id: id, status: status.rawValue, projectID: projectID)
        return try makeBoardTask(record).requiredTask()
    }

    @discardableResult
    public func moveTasks(ids: [Int64], to status: ProjectTaskStatus) throws -> [ProjectBoardTask] {
        try connection.transaction {
            try ids.map { try moveTask(id: $0, to: status) }
        }
    }

    @discardableResult
    public func moveTasks(ids: [Int64], toProjectID projectID: Int64) throws -> [ProjectBoardTask] {
        try connection.transaction {
            try ids.map { taskID in
                let current = try taskStore.get(id: taskID)
                let status = ProjectTaskStatus.normalized(current.status)
                try prepareProjectForTaskMutation(projectID: projectID, taskStatus: status)
                let record = try taskStore.updateFields(id: taskID, projectID: .set(projectID))
                return try makeBoardTask(record).requiredTask()
            }
        }
    }

    public func deleteTask(id: Int64) throws {
        try taskStore.delete(id: id)
    }

    func deleteForUndo(id: Int64) throws -> TaskReviewArchive? {
        var archive: TaskReviewArchive?
        _ = try taskStore.delete(id: id, expectedSnapshotFingerprint: nil) {
            archive = try TaskReviewArchive(connection: self.connection, taskID: id)
        }
        return archive
    }

    /// Delete Undo crosses several foreign-key-linked tables. Restoring them in
    /// one SQLite transaction avoids relying on best-effort compensating
    /// deletes, which can fail for the same storage error as a capture insert.
    func restoreDeletedTask(
        from snapshot: ProjectBoardTask,
        triageRecord: InboxTriageRecord?,
        captures: [InboxCaptureRecord],
        reviews: TaskReviewArchive?
    ) throws -> ProjectBoardTask {
        try connection.transaction {
            let restoredTask = try restoreTask(from: snapshot)
            try reviews?.restore(connection: connection, taskID: restoredTask.id)
            if let triageRecord {
                let restoredRecord = try InboxTriageRecord(
                    taskID: restoredTask.id,
                    disposition: triageRecord.disposition,
                    reviewAt: triageRecord.reviewAt,
                    updatedAt: triageRecord.updatedAt
                )
                try upsertInboxTriageRecord(restoredRecord)
            }

            let captureStore = SQLiteInboxCaptureStore(connection: connection)
            for capture in captures {
                _ = try captureStore.createVoiceCapture(InboxVoiceCaptureDraft(
                    taskID: restoredTask.id,
                    audioFilePath: capture.audioFilePath,
                    durationSeconds: capture.durationSeconds,
                    transcript: capture.transcript,
                    interpretationSummary: capture.interpretationSummary,
                    memo: capture.memo,
                    classificationStatus: capture.classificationStatus,
                    transcriptionStatus: capture.transcriptionStatus,
                    createdAt: capture.createdAt
                ))
            }
            return restoredTask
        }
    }

    @discardableResult
    public func restoreTask(from snapshot: ProjectBoardTask) throws -> ProjectBoardTask {
        let normalized = try normalizedDraft(ProjectBoardTaskDraft(
            projectID: snapshot.projectID,
            title: snapshot.title,
            detail: snapshot.detail,
            status: snapshot.status,
            priority: snapshot.priority,
            dueAt: snapshot.dueAt,
            recurrence: snapshot.recurrence
        ))
        try prepareProjectForTaskMutation(projectID: normalized.projectID, taskStatus: normalized.status)
        // Undo restores completion history too. Stamping "now" for a restored
        // done task would corrupt Done analytics, so reuse the backup-restore
        // insert that keeps the original completed_at value.
        let record = try taskStore.createForBackupRestore(
            TaskCreateDraft(
                title: normalized.title,
                projectID: normalized.projectID,
                dueAt: normalized.dueAt,
                priority: normalized.priority.rawValue,
                sourceCommand: "app.project-board",
                status: normalized.status.rawValue,
                detail: normalized.detail,
                recurrence: normalized.recurrence
            ),
            completedAt: snapshot.completedAt
        )
        return try makeBoardTask(record).requiredTask()
    }

    @discardableResult
    public func applyTaskUndoSnapshot(_ snapshot: ProjectBoardTask) throws -> ProjectBoardTask {
        let normalized = try normalizedDraft(ProjectBoardTaskDraft(
            projectID: snapshot.projectID,
            title: snapshot.title,
            detail: snapshot.detail,
            status: snapshot.status,
            priority: snapshot.priority,
            dueAt: snapshot.dueAt,
            recurrence: snapshot.recurrence
        ))
        try prepareProjectForTaskMutation(projectID: normalized.projectID, taskStatus: normalized.status)
        // Undo puts a previous state back verbatim. Routing a done transition
        // through completeAndRegenerate here would spawn a duplicate next
        // occurrence for recurring tasks whose completion was just undone.
        let record = try taskStore.updateFields(
            id: snapshot.id,
            title: normalized.title,
            status: normalized.status.rawValue,
            detail: normalized.detail.isEmpty ? .clear : .set(normalized.detail),
            dueAt: normalized.dueAt.map { .set($0) } ?? .clear,
            priority: .set(normalized.priority.rawValue),
            projectID: .set(normalized.projectID),
            recurrence: normalized.recurrence.map { .set($0) } ?? .clear
        )
        // updateFields intentionally records completion history on a done
        // transition. Undo must restore the snapshot's exact history value,
        // including clearing a timestamp when the original task was open.
        try connection.execute(
            "UPDATE tasks SET completed_at = ? WHERE id = ?;",
            parameters: [SQLiteValue(snapshot.completedAt), .integer(snapshot.id)]
        )
        let restored = try taskStore.get(id: record.id)
        return try makeBoardTask(restored).requiredTask()
    }

    @discardableResult
    public func createProjectArtifact(projectID: Int64, expectedPath: String) throws -> ProjectBoardArtifact {
        let project = try projectStore.getForProjectBoard(id: projectID)
        if project.status == "archived" {
            throw ProjectBoardStoreError.archivedProjectCannotAcceptArtifacts
        }

        let normalizedPath = try normalizedArtifactPath(expectedPath)
        let workspacePath = URL(fileURLWithPath: normalizedPath).deletingLastPathComponent().path
        let record = try artifactStore.create(
            projectID: projectID,
            workspacePath: workspacePath,
            expectedPath: normalizedPath,
            createdState: .expected
        )
        return makeBoardArtifact(record)
    }

    // One read binds the selected link to its current project and local workspace grant.
    // A task's inferred project does not confer access to its attachments.
    func artifactLink(projectID: Int64, artifact: ProjectBoardArtifact) throws -> SQLiteMaterializedRow {
        let rows = try connection.queryRows("""
            SELECT p.workspace_path, p.workspace_bookmark, p.status, a.created_state, a.updated_at,
                   strftime('%Y-%m-%dT%H:%M:%SZ', a.created_at) AS registered
            FROM artifacts AS a JOIN projects AS p ON p.id = a.project_id
            WHERE a.id = ? AND p.id = ? AND a.expected_path = ? AND a.task_id IS NULL
              AND p.status IN ('active', 'completed') AND a.created_state IN ('expected', 'created')
              AND p.workspace_bookmark IS NOT NULL AND p.workspace_path IS NOT NULL;
            """, parameters: [.integer(artifact.id), .integer(projectID), .text(artifact.expectedPath)])
        guard artifact.projectID == projectID, artifact.taskID == nil, let row = rows.first else {
            throw ArtifactStoreError.notFound(artifact.id)
        }
        return row
    }

    public func deleteProjectArtifact(id: Int64) throws {
        try artifactStore.delete(id: id)
    }

    @discardableResult
    public func createProjectMilestone(projectID: Int64, title: String, dueAt: String?) throws -> ProjectBoardMilestone {
        _ = try projectStore.getForProjectBoard(id: projectID)
        let milestoneTitle = try normalizedMilestoneTitle(title)
        let record = try milestoneStore.create(projectID: projectID, title: milestoneTitle, dueAt: normalizedOptionalDateString(dueAt))
        return makeBoardMilestone(record)
    }

    @discardableResult
    public func updateProjectMilestone(id: Int64, title: String, dueAt: String?, isCompleted: Bool) throws -> ProjectBoardMilestone {
        let milestoneTitle = try normalizedMilestoneTitle(title)
        let record = try milestoneStore.update(id: id, title: milestoneTitle, dueAt: normalizedOptionalDateString(dueAt), isCompleted: isCompleted)
        return makeBoardMilestone(record)
    }

    public func deleteProjectMilestone(id: Int64) throws {
        try milestoneStore.delete(id: id)
    }

    private func prepareProjectForTaskMutation(projectID: Int64, taskStatus: ProjectTaskStatus) throws {
        let project = try projectStore.getForProjectBoard(id: projectID)
        if project.status == "archived" {
            throw ProjectBoardStoreError.archivedProjectCannotAcceptTasks
        }

        if project.status == "completed", taskStatus != .done {
            _ = try projectStore.updateStatusForProjectBoard(id: projectID, status: "active")
        }
    }

    private func ensureProjects(includeArchived: Bool) throws -> [ProjectRecord] {
        let activeProjects = try projectStore.listForProjectBoard()
        if activeProjects.isEmpty {
            _ = try projectStore.create(title: "Inbox", tags: ["local"], sourceCommand: "app.project-board")
        }

        return try projectStore.listForProjectBoard(includeArchived: includeArchived)
    }

    private func loadBoardData(includeArchived: Bool) throws -> (
        projects: [ProjectRecord],
        tasks: [ProjectBoardTask],
        artifacts: [ProjectBoardArtifact],
        milestones: [ProjectBoardMilestone]
    ) {
        var projects = try ensureProjects(includeArchived: includeArchived)
        var projectIDs = Set(projects.map(\.id))
        let taskRecords = if includeArchived {
            try taskStore.listForProjectBoard()
        } else {
            try taskStore.listForProjectBoard(projectIDs: projectIDs, includeDanglingReferences: true)
        }
        let taskIDs = Set(taskRecords.map(\.id))
        let artifacts = try (includeArchived
            ? artifactStore.listForProjectBoard()
            : artifactStore.listForProjectBoard(projectIDs: projectIDs, taskIDs: taskIDs)
        ).map(makeBoardArtifact(_:))
        let milestones = try (includeArchived
            ? milestoneStore.listForProjectBoard()
            : milestoneStore.listForProjectBoard(projectIDs: projectIDs)
        ).map(makeBoardMilestone(_:))
        let fallbackProjectID: Int64?

        let danglingProjectTasks = taskRecords.filter { task in
            task.projectID.map { !projectIDs.contains($0) } ?? false
        }

        if taskRecords.contains(where: { task in task.projectID.map { !projectIDs.contains($0) } ?? true }) {
            fallbackProjectID = try ensureActiveInboxProject().id
            projects = try projectStore.listForProjectBoard(includeArchived: includeArchived)
            projectIDs = Set(projects.map(\.id))
            for task in danglingProjectTasks {
                recordPersistenceAudit(
                    action: "project_board.repair_candidate",
                    metadata: [
                        "record_type": "task",
                        "record_id": "\(task.id)",
                        "column": "tasks.project_id",
                        "reason": "dangling_project_reference"
                    ]
                )
            }
        } else {
            fallbackProjectID = nil
        }

        let tasks = try taskRecords.compactMap { record in
            do {
                return try makeBoardTask(
                    record,
                    fallbackProjectID: fallbackProjectID,
                    projectIDs: projectIDs
                ).requiredTask()
            } catch let error as LocalStoreDecodingError where error.isProjectBoardSkippableRecord {
                // A single corrupted imported task must not make the whole board unavailable; mutation paths still validate strictly.
                recordSkippedTask(record, error: error)
                return nil
            }
        }
        return (projects, tasks, artifacts, milestones)
    }

    private func ensureActiveInboxProject() throws -> ProjectRecord {
        if let inbox = try projectStore.listForProjectBoard().first(where: {
            $0.title.caseInsensitiveCompare("Inbox") == .orderedSame
        }) {
            return inbox
        }

        return try projectStore.create(title: "Inbox", tags: ["local"], sourceCommand: "app.project-board")
    }

    private func inboxTriageRecord(for task: TaskRecord) throws -> InboxTriageRecord {
        if let persisted = try loadInboxTriageRecords(taskIDs: [task.id])[task.id] {
            return persisted
        }

        let disposition: InboxTriageDisposition = switch ProjectTaskStatus.normalized(task.status) {
        case .done:
            .task
        default:
            task.dueAt == nil ? .unprocessed : .scheduled
        }
        return try InboxTriageRecord(
            taskID: task.id,
            disposition: disposition,
            reviewAt: nil,
            updatedAt: task.updatedAt ?? task.createdAt ?? triageTimestamp()
        )
    }

    private func inboxTriageRecord(from row: SQLiteMaterializedRow) throws -> InboxTriageRecord {
        let rawDisposition = try row.string("disposition")
        guard let disposition = InboxTriageDisposition(rawValue: rawDisposition) else {
            throw LocalStoreDecodingError.invalidEnum(
                column: "inbox_triage_records.disposition",
                value: rawDisposition
            )
        }
        return try InboxTriageRecord(
            taskID: row.int64("task_id"),
            disposition: disposition,
            reviewAt: try row.optionalString("review_at"),
            updatedAt: try row.string("updated_at")
        )
    }

    private func upsertInboxTriageRecord(
        taskID: Int64,
        disposition: InboxTriageDisposition,
        reviewAt: String?,
        updatedAt: String
    ) throws {
        _ = try InboxTriageRecord(
            taskID: taskID,
            disposition: disposition,
            reviewAt: reviewAt,
            updatedAt: updatedAt
        )
        try connection.execute(
            """
            INSERT INTO inbox_triage_records (task_id, disposition, review_at, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(task_id) DO UPDATE SET
                disposition = excluded.disposition,
                review_at = excluded.review_at,
                updated_at = excluded.updated_at;
            """,
            parameters: [
                .integer(taskID),
                .text(disposition.rawValue),
                SQLiteValue(reviewAt),
                .text(updatedAt)
            ]
        )
    }

    private func upsertInboxTriageRecord(_ record: InboxTriageRecord) throws {
        try upsertInboxTriageRecord(
            taskID: record.taskID,
            disposition: record.disposition,
            reviewAt: record.reviewAt,
            updatedAt: record.updatedAt
        )
    }

    private func triageTimestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private func normalizedDraft(_ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTaskDraft {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }

        let detail = draft.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let dueAt = draft.dueAt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let recurrence = draft.recurrence?.trimmingCharacters(in: .whitespacesAndNewlines)

        return ProjectBoardTaskDraft(
            projectID: draft.projectID,
            title: title,
            detail: detail,
            status: draft.status,
            priority: draft.priority,
            dueAt: dueAt?.isEmpty == true ? nil : dueAt,
            recurrence: recurrence?.isEmpty == true ? nil : recurrence
        )
    }

    private func normalizedProjectTitle(_ title: String) throws -> String {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyProjectTitle
        }

        return normalizedTitle
    }

    private func normalizedMilestoneTitle(_ title: String) throws -> String {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }
        return normalizedTitle
    }

    private func normalizedOptionalDateString(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == true ? nil : trimmed
    }

    private func normalizedArtifactPath(_ path: String) throws -> String {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            throw ProjectBoardStoreError.emptyArtifactPath
        }

        let expandedPath = NSString(string: trimmedPath).expandingTildeInPath
        guard NSString(string: expandedPath).isAbsolutePath else {
            throw ProjectBoardStoreError.nonAbsoluteArtifactPath
        }

        return URL(fileURLWithPath: expandedPath).standardizedFileURL.path
    }

    private func normalizedWorkspacePath(_ path: String?) throws -> String? {
        guard let path else {
            return nil
        }
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            return nil
        }

        let expandedPath = NSString(string: trimmedPath).expandingTildeInPath
        guard NSString(string: expandedPath).isAbsolutePath else {
            throw ProjectBoardStoreError.nonAbsoluteWorkspacePath
        }

        return URL(fileURLWithPath: expandedPath, isDirectory: true).standardizedFileURL.path
    }

    private func workspaceDisplayName(for path: String?) -> String? {
        guard let path else {
            return nil
        }

        let lastComponent = URL(fileURLWithPath: path, isDirectory: true).lastPathComponent
        guard !lastComponent.isEmpty else {
            return String(localized: "Selected directory")
        }
        return lastComponent
    }

    private func makeBoardProject(
        project: ProjectRecord,
        indexes: ProjectBoardStoreIndexes = .empty
    ) -> ProjectBoardProject {
        let projectTasks = indexes.tasksByProjectID[project.id, default: []]
        let projectArtifacts = indexes.artifactsByProjectID[project.id, default: []]
        let columns = ProjectTaskStatus.allCases.map { status in
            ProjectBoardColumn(
                status: status,
                tasks: projectTasks
                    .filter { $0.status == status }
                    .sorted { $0.id > $1.id }
            )
        }
        let openCount = projectTasks.filter { $0.status != .done }.count
        let subtitle = "\(openCount) open / \(projectTasks.count) total"
        return ProjectBoardProject(
            id: project.id,
            title: project.title,
            status: project.status,
            subtitle: subtitle,
            hasWorkspaceDirectory: project.workspacePath != nil,
            hasWorkspaceBookmark: project.workspaceBookmarkData?.isEmpty == false,
            workspacePath: project.workspacePath,
            workspaceDisplayName: workspaceDisplayName(for: project.workspacePath),
            columns: columns,
            artifacts: projectArtifacts,
            milestones: indexes.milestonesByProjectID[project.id, default: []]
        )
    }

    func currentReviewRecord(_ task: ProjectBoardTask, forUpdate: Bool = true) throws -> TaskRecord {
        let record = try taskStore.get(id: task.id)
        guard try makeBoardTask(record) == task else { throw ProductFailure.stale }
        guard !forUpdate || (task.status != .blocked && task.status != .done) else { throw ProductFailure.stale }
        if forUpdate {
            guard try projectStore.get(id: task.projectID).status == "active"
            else { throw ProductFailure.stale }
        }
        return record
    }

    private func makeBoardTask(
        _ record: TaskRecord,
        fallbackProjectID: Int64? = nil,
        projectIDs: Set<Int64>? = nil
    ) throws -> ProjectBoardTask? {
        let rawProjectID = record.projectID
        let projectID = if let rawProjectID, projectIDs?.contains(rawProjectID) != false {
            rawProjectID
        } else {
            fallbackProjectID
        }

        guard let projectID else {
            return nil
        }

        return ProjectBoardTask(
            id: record.id,
            projectID: projectID,
            title: record.title,
            detail: record.detail ?? "",
            status: ProjectTaskStatus.normalized(record.status),
            priority: try ProjectTaskPriority.normalized(record.priority, column: "tasks.priority"),
            dueAt: record.dueAt,
            completedAt: record.completedAt,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            recurrence: record.recurrence,
            // Only expose the deterministic evidence marker to the
            // presentation layer. Other source commands are persistence
            // details and would make board snapshots noisier and less stable.
            sourceCommand: record.sourceCommand == "ui-evidence" ? record.sourceCommand : nil
        )
    }

    private func makeBoardArtifact(_ record: ArtifactRecord) -> ProjectBoardArtifact {
        ProjectBoardArtifact(
            id: record.id,
            projectID: record.projectID,
            taskID: record.taskID,
            expectedPath: record.expectedPath,
            createdState: record.createdState,
            lastModifiedAt: record.lastModifiedAt
        )
    }

    private func makeBoardMilestone(_ record: ProjectMilestoneRecord) -> ProjectBoardMilestone {
        ProjectBoardMilestone(
            id: record.id,
            projectID: record.projectID,
            title: record.title,
            dueAt: record.dueAt,
            isCompleted: record.isCompleted
        )
    }

    private func recordSkippedTask(_ record: TaskRecord, error: LocalStoreDecodingError) {
        guard let auditReason = error.projectBoardAuditReason else {
            return
        }

        recordPersistenceAudit(
            action: "project_board.record_skipped",
            metadata: [
                "record_type": "task",
                "record_id": "\(record.id)",
                "column": auditReason.column,
                "reason": auditReason.reason
            ]
        )
    }

    private func recordPersistenceAudit(action: String, metadata: [String: String]) {
        guard let auditLogger else {
            return
        }

        do {
            try auditLogger.record(AuditEvent(
                category: "persistence",
                action: action,
                status: .skipped,
                metadata: metadata
            ))
        } catch {
            // Repair diagnostics are best-effort; losing the audit row must not turn a recoverable board load into an outage.
        }
    }
}

extension SQLiteProjectBoardStore: ProjectBoardDeleteUndoRestoring {}

private extension LocalStoreDecodingError {
    var isProjectBoardSkippableRecord: Bool {
        switch self {
        case .invalidEnum(column: "tasks.priority", value: _):
            true
        default:
            false
        }
    }

    var projectBoardAuditReason: (column: String, reason: String)? {
        switch self {
        case .invalidEnum(column: "tasks.priority", value: _):
            ("tasks.priority", "unsupported_priority")
        default:
            nil
        }
    }
}

private extension Optional where Wrapped == ProjectBoardTask {
    func requiredTask() throws -> ProjectBoardTask {
        guard let self else {
            throw DatabaseError.stepFailed("Task did not have a project.")
        }
        return self
    }
}
