import Foundation
@testable import SuisuiCore

final class InMemoryProjectBoardStore: ProjectBoardStore, @unchecked Sendable {
    private var snapshot: ProjectBoardSnapshot
    private var nextTaskID: Int64
    private var nextArtifactID: Int64
    private var nextMilestoneID: Int64
    private var inboxRecordsByTaskID: [Int64: InboxTriageRecord]
    var inboxTriageReadError: Error?
    var snapshotReadError: Error?

    init(
        snapshot: ProjectBoardSnapshot = ProjectBoardSnapshot(projects: [
            ProjectBoardProject(
                id: 1,
                title: "Inbox",
                status: "active",
                subtitle: "0 open / 0 total",
                columns: ProjectTaskStatus.allCases.map { ProjectBoardColumn(status: $0, tasks: []) }
            )
        ]),
        inboxTriageReadError: Error? = nil
    ) {
        self.snapshot = snapshot
        self.nextTaskID = snapshot.projects.flatMap(\.tasks).map(\.id).max().map { $0 + 1 } ?? 1
        self.nextArtifactID = snapshot.projects.flatMap(\.artifacts).map(\.id).max().map { $0 + 1 } ?? 1
        self.nextMilestoneID = snapshot.projects.flatMap(\.milestones).map(\.id).max().map { $0 + 1 } ?? 1
        self.inboxRecordsByTaskID = [:]
        self.inboxTriageReadError = inboxTriageReadError
    }

    func loadSnapshot() throws -> ProjectBoardSnapshot {
        if let snapshotReadError { throw snapshotReadError }
        return snapshot
    }

    func loadSnapshot(includeArchived: Bool) throws -> ProjectBoardSnapshot {
        if let snapshotReadError { throw snapshotReadError }
        if includeArchived {
            return snapshot
        }

        return ProjectBoardSnapshot(projects: snapshot.projects.filter { !$0.isArchived })
    }

    func loadInboxTriageRecords(taskIDs: Set<Int64>) throws -> [Int64: InboxTriageRecord] {
        if let inboxTriageReadError {
            throw inboxTriageReadError
        }
        return Dictionary(uniqueKeysWithValues: taskIDs.compactMap { taskID in
            inboxRecordsByTaskID[taskID].map { (taskID, $0) }
        })
    }

    @discardableResult
    func createInboxTask(_ draft: InboxTaskDraft) throws -> ProjectBoardTask {
        let normalizedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }
        let inbox: ProjectBoardProject
        if let existing = snapshot.projects.first(where: { $0.title == "Inbox" }) {
            inbox = existing
        } else {
            inbox = try createProject(title: "Inbox")
        }
        let task = try createTask(ProjectBoardTaskDraft(
            projectID: inbox.id,
            title: normalizedTitle,
            detail: draft.detail,
            status: .backlog,
            priority: draft.priority,
            dueAt: draft.dueAt
        ))
        inboxRecordsByTaskID[task.id] = try InboxTriageRecord(
            taskID: task.id,
            disposition: .unprocessed,
            reviewAt: nil,
            updatedAt: Self.nowTriageAt()
        )
        return task
    }

    @discardableResult
    func performInboxTriage(
        taskID: Int64,
        action: InboxTriageAction,
        referenceDate: Date,
        calendar: Calendar
    ) throws -> InboxTriageMutation {
        let originalSnapshot = snapshot
        let originalRecords = inboxRecordsByTaskID
        let originalNextTaskID = nextTaskID
        let originalNextArtifactID = nextArtifactID
        let originalNextMilestoneID = nextMilestoneID
        do {
            let originalTask = try findTask(id: taskID)
            let originalRecord = inboxRecordsByTaskID[taskID]
                ?? Self.derivedInboxRecord(for: originalTask)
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
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(
                        status: .planned,
                        dueAt: .some(ISO8601DateFormatter().string(from: referenceDate))
                    )
                )
                createdProjectID = nil
                disposition = .scheduled
                reviewAt = nil
            case .reviewLater:
                updatedTask = originalTask
                createdProjectID = nil
                disposition = .reviewLater
                reviewAt = ISO8601DateFormatter().string(
                    from: try InboxReviewClock.nextReviewDate(after: referenceDate, calendar: calendar)
                )
            case .makeProject:
                let project = try createProject(title: originalTask.title)
                updatedTask = try updateTask(
                    id: taskID,
                    originalTask.inboxDraft(projectID: project.id, status: .planned)
                )
                createdProjectID = project.id
                disposition = .project
                reviewAt = nil
            case .moveToProject(let projectID):
                updatedTask = try updateTask(id: taskID, originalTask.inboxDraft(projectID: projectID))
                createdProjectID = nil
                disposition = .project
                reviewAt = nil
            case .complete:
                updatedTask = try updateTask(id: taskID, originalTask.inboxDraft(status: .done))
                createdProjectID = nil
                disposition = .task
                reviewAt = nil
            case .reopen:
                updatedTask = try updateTask(id: taskID, originalTask.inboxDraft(status: .planned))
                createdProjectID = nil
                disposition = .task
                reviewAt = nil
            }

            inboxRecordsByTaskID[taskID] = try InboxTriageRecord(
                taskID: taskID,
                disposition: disposition,
                reviewAt: reviewAt,
                updatedAt: Self.nowTriageAt()
            )
            return InboxTriageMutation(
                originalTask: originalTask,
                originalRecord: originalRecord,
                updatedTask: updatedTask,
                createdProjectID: createdProjectID
            )
        } catch {
            snapshot = originalSnapshot
            inboxRecordsByTaskID = originalRecords
            nextTaskID = originalNextTaskID
            nextArtifactID = originalNextArtifactID
            nextMilestoneID = originalNextMilestoneID
            throw error
        }
    }

    @discardableResult
    func undoInboxTriage(_ mutation: InboxTriageMutation) throws -> ProjectBoardTask {
        let originalSnapshot = snapshot
        let originalRecords = inboxRecordsByTaskID
        do {
            upsert(mutation.originalTask)
            inboxRecordsByTaskID[mutation.originalTask.id] = mutation.originalRecord
            if let createdProjectID = mutation.createdProjectID {
                try deleteProject(id: createdProjectID)
            }
            return mutation.originalTask
        } catch {
            snapshot = originalSnapshot
            inboxRecordsByTaskID = originalRecords
            throw error
        }
    }

    @discardableResult
    func createProject(title: String) throws -> ProjectBoardProject {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyProjectTitle
        }

        let nextID = snapshot.projects.map(\.id).max().map { $0 + 1 } ?? 1
        let project = ProjectBoardProject(
            id: nextID,
            title: normalizedTitle,
            status: "active",
            subtitle: "0 open / 0 total",
            columns: ProjectTaskStatus.allCases.map { ProjectBoardColumn(status: $0, tasks: []) }
        )
        snapshot.projects.insert(project, at: 0)
        return project
    }

    @discardableResult
    func updateProject(id: Int64, title: String) throws -> ProjectBoardProject {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyProjectTitle
        }
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == id }) else {
            throw DatabaseError.stepFailed("Project \(id) was not found.")
        }

        snapshot.projects[projectIndex].title = normalizedTitle
        return snapshot.projects[projectIndex]
    }

    @discardableResult
    func completeProject(id: Int64) throws -> ProjectBoardProject {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == id }) else {
            throw DatabaseError.stepFailed("Project \(id) was not found.")
        }

        snapshot.projects[projectIndex].status = "completed"
        var completedTasks = snapshot.projects[projectIndex].tasks.map { task in
            ProjectBoardTask(
                id: task.id,
                projectID: task.projectID,
                title: task.title,
                detail: task.detail,
                status: .done,
                priority: task.priority,
                dueAt: task.dueAt,
                completedAt: task.completedAt ?? Self.nowCompletedAt()
            )
        }
        completedTasks.sort { $0.id > $1.id }
        for columnIndex in snapshot.projects[projectIndex].columns.indices {
            snapshot.projects[projectIndex].columns[columnIndex].tasks.removeAll()
        }
        if let doneIndex = snapshot.projects[projectIndex].columns.firstIndex(where: { $0.status == .done }) {
            snapshot.projects[projectIndex].columns[doneIndex].tasks = completedTasks
        }
        refreshProjectSubtitle(at: projectIndex)
        return snapshot.projects[projectIndex]
    }

    @discardableResult
    func archiveProject(id: Int64) throws -> ProjectBoardProject {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == id }) else {
            throw DatabaseError.stepFailed("Project \(id) was not found.")
        }

        snapshot.projects[projectIndex].status = "archived"
        let archivedProject = snapshot.projects[projectIndex]
        if snapshot.projects.allSatisfy(\.isArchived) {
            _ = try createProject(title: "Inbox")
        }
        return archivedProject
    }

    @discardableResult
    func restoreProject(id: Int64) throws -> ProjectBoardProject {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == id }) else {
            throw DatabaseError.stepFailed("Project \(id) was not found.")
        }

        snapshot.projects[projectIndex].status = "active"
        return snapshot.projects[projectIndex]
    }

    func deleteProject(id: Int64) throws {
        guard snapshot.projects.contains(where: { $0.id == id }) else {
            throw DatabaseError.stepFailed("Project \(id) was not found.")
        }

        snapshot.projects.removeAll { $0.id == id }
        if snapshot.projects.isEmpty || snapshot.projects.allSatisfy(\.isArchived) {
            _ = try createProject(title: "Inbox")
        }
    }

    @discardableResult
    func createTask(_ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }
        try prepareProjectForTaskMutation(projectID: draft.projectID, taskStatus: draft.status)

        let task = ProjectBoardTask(
            id: nextTaskID,
            projectID: draft.projectID,
            title: title,
            detail: draft.detail.trimmingCharacters(in: .whitespacesAndNewlines),
            status: draft.status,
            priority: draft.priority,
            dueAt: draft.dueAt,
            completedAt: draft.status == .done ? Self.nowCompletedAt() : nil
        )
        nextTaskID += 1
        upsert(task)
        return task
    }

    @discardableResult
    func updateTask(id: Int64, _ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }
        try prepareProjectForTaskMutation(projectID: draft.projectID, taskStatus: draft.status)

        let task = ProjectBoardTask(
            id: id,
            projectID: draft.projectID,
            title: title,
            detail: draft.detail.trimmingCharacters(in: .whitespacesAndNewlines),
            status: draft.status,
            priority: draft.priority,
            dueAt: draft.dueAt,
            completedAt: existingCompletedAt(id: id, status: draft.status)
        )
        upsert(task)
        return task
    }

    func moveTask(id: Int64, to status: ProjectTaskStatus) throws -> ProjectBoardTask {
        let task = try findTask(id: id)
        try prepareProjectForTaskMutation(projectID: task.projectID, taskStatus: status)
        let movedTask = ProjectBoardTask(
            id: task.id,
            projectID: task.projectID,
            title: task.title,
            detail: task.detail,
            status: status,
            priority: task.priority,
            dueAt: task.dueAt,
            completedAt: status == .done ? task.completedAt ?? Self.nowCompletedAt() : task.completedAt
        )
        upsert(movedTask)
        return movedTask
    }

    func moveTasks(ids: [Int64], to status: ProjectTaskStatus) throws -> [ProjectBoardTask] {
        let originalSnapshot = snapshot
        do {
            return try ids.map { try moveTask(id: $0, to: status) }
        } catch {
            snapshot = originalSnapshot
            throw error
        }
    }

    func moveTasks(ids: [Int64], toProjectID projectID: Int64) throws -> [ProjectBoardTask] {
        let originalSnapshot = snapshot
        do {
            return try ids.map { id in
                let task = try findTask(id: id)
                try prepareProjectForTaskMutation(projectID: projectID, taskStatus: task.status)
                let movedTask = ProjectBoardTask(
                    id: task.id,
                    projectID: projectID,
                    title: task.title,
                    detail: task.detail,
                    status: task.status,
                    priority: task.priority,
                    dueAt: task.dueAt,
                    completedAt: task.completedAt
                )
                upsert(movedTask)
                return movedTask
            }
        } catch {
            snapshot = originalSnapshot
            throw error
        }
    }

    func deleteTask(id: Int64) throws {
        for projectIndex in snapshot.projects.indices {
            for columnIndex in snapshot.projects[projectIndex].columns.indices {
                snapshot.projects[projectIndex].columns[columnIndex].tasks.removeAll { $0.id == id }
            }
            snapshot.projects[projectIndex].artifacts.removeAll { $0.taskID == id }
            refreshProjectSubtitle(at: projectIndex)
        }
    }

    @discardableResult
    func createProjectArtifact(projectID: Int64, expectedPath: String) throws -> ProjectBoardArtifact {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == projectID }) else {
            throw DatabaseError.stepFailed("Project \(projectID) was not found.")
        }
        guard !snapshot.projects[projectIndex].isArchived else {
            throw ProjectBoardStoreError.archivedProjectCannotAcceptArtifacts
        }

        let trimmedPath = expectedPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            throw ProjectBoardStoreError.emptyArtifactPath
        }
        let expandedPath = NSString(string: trimmedPath).expandingTildeInPath
        guard NSString(string: expandedPath).isAbsolutePath else {
            throw ProjectBoardStoreError.nonAbsoluteArtifactPath
        }

        let artifact = ProjectBoardArtifact(
            id: nextArtifactID,
            projectID: projectID,
            taskID: nil,
            expectedPath: URL(fileURLWithPath: expandedPath).standardizedFileURL.path,
            createdState: .expected,
            lastModifiedAt: nil
        )
        nextArtifactID += 1
        snapshot.projects[projectIndex].artifacts.append(artifact)
        return artifact
    }

    func deleteProjectArtifact(id: Int64) throws {
        for projectIndex in snapshot.projects.indices {
            let originalCount = snapshot.projects[projectIndex].artifacts.count
            snapshot.projects[projectIndex].artifacts.removeAll { $0.id == id }
            if snapshot.projects[projectIndex].artifacts.count != originalCount {
                return
            }
        }

        throw ArtifactStoreError.notFound(id)
    }

    @discardableResult
    func createProjectMilestone(projectID: Int64, title: String, dueAt: String?) throws -> ProjectBoardMilestone {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == projectID }) else {
            throw DatabaseError.stepFailed("Project \(projectID) was not found.")
        }
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }

        let milestone = ProjectBoardMilestone(
            id: nextMilestoneID,
            projectID: projectID,
            title: normalizedTitle,
            dueAt: dueAt?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank,
            isCompleted: false
        )
        nextMilestoneID += 1
        snapshot.projects[projectIndex].milestones.append(milestone)
        snapshot.projects[projectIndex].milestones.sort { ($0.dueAt ?? "9999") < ($1.dueAt ?? "9999") }
        return milestone
    }

    @discardableResult
    func updateProjectMilestone(id: Int64, title: String, dueAt: String?, isCompleted: Bool) throws -> ProjectBoardMilestone {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw ProjectBoardStoreError.emptyTitle
        }
        for projectIndex in snapshot.projects.indices {
            guard let milestoneIndex = snapshot.projects[projectIndex].milestones.firstIndex(where: { $0.id == id }) else {
                continue
            }
            let updated = ProjectBoardMilestone(
                id: id,
                projectID: snapshot.projects[projectIndex].id,
                title: normalizedTitle,
                dueAt: dueAt?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank,
                isCompleted: isCompleted
            )
            snapshot.projects[projectIndex].milestones[milestoneIndex] = updated
            return updated
        }
        throw ProjectMilestoneStoreError.notFound(id)
    }

    func deleteProjectMilestone(id: Int64) throws {
        for projectIndex in snapshot.projects.indices {
            let originalCount = snapshot.projects[projectIndex].milestones.count
            snapshot.projects[projectIndex].milestones.removeAll { $0.id == id }
            if snapshot.projects[projectIndex].milestones.count != originalCount {
                return
            }
        }
        throw ProjectMilestoneStoreError.notFound(id)
    }

    private func upsert(_ task: ProjectBoardTask) {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == task.projectID }) else {
            return
        }

        for existingProjectIndex in snapshot.projects.indices {
            for columnIndex in snapshot.projects[existingProjectIndex].columns.indices {
                snapshot.projects[existingProjectIndex].columns[columnIndex].tasks.removeAll { $0.id == task.id }
            }
            refreshProjectSubtitle(at: existingProjectIndex)
        }

        guard let columnIndex = snapshot.projects[projectIndex].columns.firstIndex(where: { $0.status == task.status }) else {
            return
        }

        snapshot.projects[projectIndex].columns[columnIndex].tasks.insert(task, at: 0)
        refreshProjectSubtitle(at: projectIndex)
    }

    private func findTask(id: Int64) throws -> ProjectBoardTask {
        for project in snapshot.projects {
            if let task = project.tasks.first(where: { $0.id == id }) {
                return task
            }
        }

        throw DatabaseError.stepFailed("Task \(id) was not found.")
    }

    private func existingCompletedAt(id: Int64, status: ProjectTaskStatus) -> String? {
        guard let task = try? findTask(id: id) else {
            return status == .done ? Self.nowCompletedAt() : nil
        }
        return status == .done ? task.completedAt ?? Self.nowCompletedAt() : task.completedAt
    }

    private func prepareProjectForTaskMutation(projectID: Int64, taskStatus: ProjectTaskStatus) throws {
        guard let projectIndex = snapshot.projects.firstIndex(where: { $0.id == projectID }) else {
            throw DatabaseError.stepFailed("Project \(projectID) was not found.")
        }

        if snapshot.projects[projectIndex].isArchived {
            throw ProjectBoardStoreError.archivedProjectCannotAcceptTasks
        }

        if snapshot.projects[projectIndex].isCompleted, taskStatus != .done {
            snapshot.projects[projectIndex].status = "active"
        }
    }

    private func refreshProjectSubtitle(at projectIndex: Int) {
        let tasks = snapshot.projects[projectIndex].tasks
        let openCount = tasks.filter { $0.status != .done }.count
        snapshot.projects[projectIndex].subtitle = "\(openCount) open / \(tasks.count) total"
    }

    private static func nowCompletedAt() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func nowTriageAt() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func derivedInboxRecord(for task: ProjectBoardTask) -> InboxTriageRecord {
        let disposition: InboxTriageDisposition = task.status == .done
            ? .task
            : task.dueAt == nil ? .unprocessed : .scheduled
        return try! InboxTriageRecord(
            taskID: task.id,
            disposition: disposition,
            reviewAt: nil,
            updatedAt: task.updatedAt ?? task.createdAt ?? nowTriageAt()
        )
    }
}

private extension String {
    var nilIfBlank: String? {
        isEmpty ? nil : self
    }
}

final class InMemoryDailyCheckStateStore: DailyCheckStateStore, @unchecked Sendable {
    private var storedLastRunAt: Date?
    private let lock = NSLock()

    init(lastRunAt: Date? = nil) {
        self.storedLastRunAt = lastRunAt
    }

    func lastRunAt() throws -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return storedLastRunAt
    }

    func recordRun(at date: Date) throws {
        lock.lock()
        defer { lock.unlock() }
        storedLastRunAt = date
    }
}

final class InMemoryLaunchAtLoginClient: LaunchAtLoginClient, @unchecked Sendable {
    private var isEnabled: Bool
    private let lock = NSLock()

    init(isEnabled: Bool = false) {
        self.isEnabled = isEnabled
    }

    func status() -> LaunchAtLoginStatus {
        lock.lock()
        defer { lock.unlock() }
        return isEnabled ? .enabled : .disabled
    }

    func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginStatus {
        lock.lock()
        defer { lock.unlock() }
        isEnabled = enabled
        return isEnabled ? .enabled : .disabled
    }
}

final class InMemoryNotificationClient: NotificationClient, @unchecked Sendable {
    private let authorizationStatus: ToolClientAuthorizationStatus
    private var records: [NotificationRecord]
    private var nextID: Int
    private let lock = NSLock()

    init(authorizationStatus: ToolClientAuthorizationStatus = .authorized) {
        self.authorizationStatus = authorizationStatus
        self.records = []
        self.nextID = 1
    }

    func schedule(_ draft: NotificationDraft) throws -> NotificationRecord {
        try ensureAuthorized()
        lock.lock()
        defer { lock.unlock() }

        let id = draft.identifierHint ?? "notification-\(nextID)"
        nextID += 1
        let record = NotificationRecord(id: id, title: draft.title, body: draft.body, scheduledAt: draft.scheduledAt)
        records.append(record)
        return record
    }

    func cancel(id: String) throws {
        try ensureAuthorized()
        lock.lock()
        defer { lock.unlock() }

        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw ToolClientError.notFound("Notification \(id) was not found.")
        }
        records.remove(at: index)
    }

    func listScheduled() throws -> [NotificationRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    private func ensureAuthorized() throws {
        guard authorizationStatus == .authorized else {
            throw ToolClientError.permissionDenied("Notification permission is denied.")
        }
    }
}

final class InMemoryCalendarClient: CalendarClient, @unchecked Sendable {
    private let authorizationStatus: ToolClientAuthorizationStatus
    private var records: [CalendarEventRecord]
    private var nextID: Int
    private let lock = NSLock()

    init(authorizationStatus: ToolClientAuthorizationStatus = .authorized) {
        self.authorizationStatus = authorizationStatus
        self.records = []
        self.nextID = 1
    }

    func createEvent(_ draft: CalendarEventDraft) throws -> CalendarEventRecord {
        try ensureAuthorized()
        lock.lock()
        defer { lock.unlock() }

        let record = CalendarEventRecord(id: "calendar-event-\(nextID)", draft: draft)
        nextID += 1
        records.append(record)
        return record
    }

    func listEvents() throws -> [CalendarEventRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    private func ensureAuthorized() throws {
        guard authorizationStatus == .authorized else {
            throw ToolClientError.permissionDenied("Calendar permission is denied.")
        }
    }
}

final class InMemoryReminderClient: ReminderClient, @unchecked Sendable {
    private let authorizationStatus: ToolClientAuthorizationStatus
    private var records: [ReminderRecord]
    private var nextID: Int
    private let lock = NSLock()

    init(authorizationStatus: ToolClientAuthorizationStatus = .authorized) {
        self.authorizationStatus = authorizationStatus
        self.records = []
        self.nextID = 1
    }

    func create(_ draft: ReminderDraft) throws -> ReminderRecord {
        try ensureAuthorized()
        lock.lock()
        defer { lock.unlock() }

        let record = ReminderRecord(
            id: "reminder-\(nextID)",
            title: draft.title,
            dueAt: draft.dueAt,
            listName: draft.listName,
            isCompleted: false
        )
        nextID += 1
        records.append(record)
        return record
    }

    func markComplete(id: String) throws -> ReminderRecord {
        try ensureAuthorized()
        lock.lock()
        defer { lock.unlock() }

        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw ToolClientError.notFound("Reminder \(id) was not found.")
        }
        records[index].isCompleted = true
        return records[index]
    }

    func list() throws -> [ReminderRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    private func ensureAuthorized() throws {
        guard authorizationStatus == .authorized else {
            throw ToolClientError.permissionDenied("Reminder permission is denied.")
        }
    }
}

final class InMemoryMailDraftClient: MailDraftClient, @unchecked Sendable {
    private var records: [MailDraftRecord]
    private var nextID: Int
    private let lock = NSLock()

    init() {
        self.records = []
        self.nextID = 1
    }

    func createTextDraft(to: String?, subject: String, body: String) throws -> MailDraftRecord {
        lock.lock()
        defer { lock.unlock() }

        let record = MailDraftRecord(id: "mail-draft-\(nextID)", to: to, subject: subject, body: body)
        nextID += 1
        records.append(record)
        return record
    }

    func listDrafts() throws -> [MailDraftRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }
}

/// Counts board snapshot reads and can fail chosen reads (1-based call
/// numbers) to exercise reload and retry paths.
final class CountingProjectBoardStore: ProjectBoardStore, @unchecked Sendable {
    private let wrapped: any ProjectBoardStore
    private let lock = NSLock()

    private(set) var loadSnapshotCallCount = 0
    var failingLoadCallNumbers: Set<Int> = []
    var createTaskError: Error?

    init(snapshot: ProjectBoardSnapshot = ProjectBoardSnapshot(projects: [
        ProjectBoardProject(
            id: 1,
            title: "Inbox",
            status: "active",
            subtitle: "0 open / 0 total",
            columns: ProjectTaskStatus.allCases.map { ProjectBoardColumn(status: $0, tasks: []) }
        )
    ])) {
        self.wrapped = InMemoryProjectBoardStore(snapshot: snapshot)
    }

    init(wrapping store: any ProjectBoardStore) {
        self.wrapped = store
    }

    private func recordLoad() throws {
        loadSnapshotCallCount += 1
        if failingLoadCallNumbers.contains(loadSnapshotCallCount) {
            throw NSError(domain: "CountingProjectBoardStore", code: loadSnapshotCallCount)
        }
    }

    func loadSnapshot() throws -> ProjectBoardSnapshot {
        return try lock.withLock {
            try recordLoad()
            return try wrapped.loadSnapshot()
        }
    }

    func loadSnapshot(includeArchived: Bool) throws -> ProjectBoardSnapshot {
        return try lock.withLock {
            try recordLoad()
            return try wrapped.loadSnapshot(includeArchived: includeArchived)
        }
    }

    func createProject(title: String) throws -> ProjectBoardProject {
        try wrapped.createProject(title: title)
    }

    func updateProject(id: Int64, title: String) throws -> ProjectBoardProject {
        try wrapped.updateProject(id: id, title: title)
    }

    func completeProject(id: Int64) throws -> ProjectBoardProject {
        try wrapped.completeProject(id: id)
    }

    func archiveProject(id: Int64) throws -> ProjectBoardProject {
        try wrapped.archiveProject(id: id)
    }

    func restoreProject(id: Int64) throws -> ProjectBoardProject {
        try wrapped.restoreProject(id: id)
    }

    func setProjectWorkspacePath(id: Int64, path: String?, bookmarkData: Data?) throws -> ProjectBoardProject {
        try wrapped.setProjectWorkspacePath(id: id, path: path, bookmarkData: bookmarkData)
    }

    func deleteProject(id: Int64) throws {
        try wrapped.deleteProject(id: id)
    }

    func createTask(_ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        if let createTaskError { throw createTaskError }
        return try wrapped.createTask(draft)
    }

    func loadInboxTriageRecords(taskIDs: Set<Int64>) throws -> [Int64: InboxTriageRecord] {
        try wrapped.loadInboxTriageRecords(taskIDs: taskIDs)
    }

    func createInboxTask(_ draft: InboxTaskDraft) throws -> ProjectBoardTask {
        try wrapped.createInboxTask(draft)
    }

    func performInboxTriage(
        taskID: Int64,
        action: InboxTriageAction,
        referenceDate: Date,
        calendar: Calendar
    ) throws -> InboxTriageMutation {
        try wrapped.performInboxTriage(
            taskID: taskID,
            action: action,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    func undoInboxTriage(_ mutation: InboxTriageMutation) throws -> ProjectBoardTask {
        try wrapped.undoInboxTriage(mutation)
    }

    func updateTask(id: Int64, _ draft: ProjectBoardTaskDraft) throws -> ProjectBoardTask {
        try wrapped.updateTask(id: id, draft)
    }

    func moveTask(id: Int64, to status: ProjectTaskStatus) throws -> ProjectBoardTask {
        try wrapped.moveTask(id: id, to: status)
    }

    func moveTasks(ids: [Int64], to status: ProjectTaskStatus) throws -> [ProjectBoardTask] {
        try wrapped.moveTasks(ids: ids, to: status)
    }

    func moveTasks(ids: [Int64], toProjectID projectID: Int64) throws -> [ProjectBoardTask] {
        try wrapped.moveTasks(ids: ids, toProjectID: projectID)
    }

    func deleteTask(id: Int64) throws {
        try wrapped.deleteTask(id: id)
    }

    func createProjectArtifact(projectID: Int64, expectedPath: String) throws -> ProjectBoardArtifact {
        try wrapped.createProjectArtifact(projectID: projectID, expectedPath: expectedPath)
    }

    func deleteProjectArtifact(id: Int64) throws {
        try wrapped.deleteProjectArtifact(id: id)
    }

    func createProjectMilestone(projectID: Int64, title: String, dueAt: String?) throws -> ProjectBoardMilestone {
        try wrapped.createProjectMilestone(projectID: projectID, title: title, dueAt: dueAt)
    }

    func updateProjectMilestone(id: Int64, title: String, dueAt: String?, isCompleted: Bool) throws -> ProjectBoardMilestone {
        try wrapped.updateProjectMilestone(id: id, title: title, dueAt: dueAt, isCompleted: isCompleted)
    }

    func deleteProjectMilestone(id: Int64) throws {
        try wrapped.deleteProjectMilestone(id: id)
    }
}
