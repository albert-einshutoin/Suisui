import Foundation

/// Undo owns these rows only until its bounded in-memory entry expires.
/// A recreated task has a new identity. History returns, authority and reminders do not.
struct TaskReviewArchive: Equatable, Sendable {
    let rows: [SQLiteMaterializedRow]
    let generation: Int64

    static func epoch(_ connection: SQLiteConnection) throws -> Int64 {
        guard let row = try connection.queryRows("SELECT generation FROM task_review_measurement_epoch WHERE id = 1").first
        else { throw ProductFailure.uncertain }
        return try row.int64("generation")
    }

    init?(connection: SQLiteConnection, taskID: Int64) throws {
        guard try connection.tableExists("task_review_decisions") else { return nil }
        rows = try connection.queryRows("""
            SELECT * FROM task_review_decisions WHERE task_id = ? AND choice IS NOT NULL ORDER BY seq LIMIT 4097
            """, parameters: [.integer(taskID)])
        guard !rows.isEmpty else { return nil }
        try ProductWire.bound(rows.count <= 4096)
        generation = try Self.epoch(connection)
    }

    func restore(connection: SQLiteConnection, taskID: Int64) throws {
        let keepTiming = try generation == Self.epoch(connection)
        for row in rows {
            try connection.execute("""
                INSERT INTO task_review_decisions
                (task_id, token, revision, project_id, policy, opened_at, choice, decided_at, initial_ms,
                 reused_at, reuse_ms, active, notice) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 'muted')
                """, parameters: [
                    .integer(taskID), .text(try row.string("token")), .integer(try row.int64("revision")),
                    .integer(try row.int64("project_id")), .text(try row.string("policy")),
                    .text(try row.string("opened_at")), .text(try row.string("choice")), .text(try row.string("decided_at")),
                    keepTiming ? SQLiteValue(try row.optionalInt64("initial_ms")) : .null,
                    keepTiming ? SQLiteValue(try row.optionalString("reused_at")) : .null,
                    keepTiming ? SQLiteValue(try row.optionalInt64("reuse_ms")) : .null
                ])
        }
    }
}

package struct TaskReviewDestination: Sendable, Equatable {
    package let projectID, taskID: Int64
}

/// A choice about the order of review. No approval or execution capability is stored here.
package struct TaskDecisionReview: Sendable {
    package enum Choice: String, Sendable { case scope, schedule }
    package enum Notice: String, Sendable { case waiting, muted, claimed, scheduled, failed }
    package struct Entry: Identifiable, Sendable {
        package let id: String
        package let choice: Choice
        package let decided: Date
        package let initialMS, reuseMS: Int64?
        package let reused: Bool
        package var savedMS: Int64? {
            guard let initialMS, let reuseMS else { return nil }
            return initialMS - reuseMS
        }
    }

    let token: String?
    let measurementEpoch: Int64
    package let choice: Choice?
    package let notice: Notice?
    package let history: [Entry]

    fileprivate static func entry(_ row: SQLiteMaterializedRow) throws -> Entry {
        guard let choice = Choice(rawValue: try row.string("choice")) else { throw ProductFailure.invalid }
        return Entry(id: try row.string("token"), choice: choice,
                     decided: try Date(row.string("decided_at"), strategy: .iso8601),
                     initialMS: try row.optionalInt64("initial_ms"), reuseMS: try row.optionalInt64("reuse_ms"),
                     reused: try row.optionalString("reused_at") != nil)
    }
}

protocol TaskDecisionReviewing: Sendable {
    func taskReview(_ task: ProjectBoardTask, begin: Bool, at now: Date) throws -> TaskDecisionReview
    func saveReview(_ task: ProjectBoardTask, session: TaskDecisionReview, choice: TaskDecisionReview.Choice,
                    elapsedMS: Int64?, at now: Date) throws -> TaskDecisionReview
    func muteReview(_ task: ProjectBoardTask, session: TaskDecisionReview, at now: Date) throws -> TaskDecisionReview
}

extension ProjectBoardViewModel {
    package var supportsTaskReview: Bool { store is any TaskDecisionReviewing }

    package func reviewTask(_ task: ProjectBoardTask, begin: Bool = false,
                            saving choice: TaskDecisionReview.Choice? = nil,
                            session: TaskDecisionReview? = nil, elapsedMS: Int64? = nil,
                            mute: Bool = false) async throws -> TaskDecisionReview {
        guard let source = store as? any TaskDecisionReviewing else { throw ProductFailure.unavailable }
        return try await Task.detached(priority: .userInitiated) {
            if let choice, let session {
                return try source.saveReview(task, session: session, choice: choice, elapsedMS: elapsedMS, at: Date())
            }
            if mute, let session { return try source.muteReview(task, session: session, at: Date()) }
            return try source.taskReview(task, begin: begin, at: Date())
        }.value
    }
}

extension SQLiteProjectBoardStore: TaskDecisionReviewing {
    private static let reviewPolicy = "task-review-v1"

    package func clearReviewMeasurements() throws {
        try connection.transaction {
            try connection.execute("UPDATE task_review_measurement_epoch SET generation = generation + 1 WHERE id = 1")
            guard connection.numberOfChanges == 1 else { throw ProductFailure.uncertain }
            try connection.execute("UPDATE task_review_decisions SET initial_ms = NULL, reuse_ms = NULL, reused_at = NULL")
        }
    }

    private func currentRecord(_ task: ProjectBoardTask, forUpdate: Bool = true) throws -> TaskRecord {
        let record = try SQLiteTaskStore(connection: connection).get(id: task.id)
        guard try makeBoardTask(record) == task else { throw ProductFailure.stale }
        guard !forUpdate || (task.status != .blocked && task.status != .done) else { throw ProductFailure.stale }
        if forUpdate {
            guard try SQLiteProjectStore(connection: connection).get(id: task.projectID).status == "active"
            else { throw ProductFailure.stale }
        }
        return record
    }

    private func activeRow(_ id: Int64) throws -> SQLiteMaterializedRow? {
        try connection.queryRows("SELECT * FROM task_review_decisions WHERE task_id = ? AND active = 1",
                                 parameters: [.integer(id)]).first
    }

    /// Reconstruct the evidence from the local owner record, never from a view's cached choice.
    private func check(_ row: SQLiteMaterializedRow, task: TaskRecord, at now: Date,
                       timeZone: String = TimeZone.current.identifier) throws -> BusinessReview.DecisionReport {
        let token = try row.string("token")
        let opened = try row.string("opened_at")
        let instant = now.ISO8601Format()
        guard let project = task.projectID, project == (try row.int64("project_id")),
              task.id == (try row.int64("task_id")), task.mutationRevision == (try row.int64("revision")),
              ProductWire.utc(opened), opened <= instant else { throw ProductFailure.stale }
        let scope = "project-\(project)", target = "task-\(task.id)", revision = "r\(task.mutationRevision)"
        let topic = "review-order", policy = Self.reviewPolicy
        guard try row.string("policy") == policy else { throw ProductFailure.stale }
        let due = try task.dueAt.map { value in
            guard let date = DeadlineDateParser.date(from: value, timeZoneIdentifier: timeZone)
            else { throw ProductFailure.invalid }
            return date.ISO8601Format()
        }
        let request = BusinessReview.Request(task: "task-review", request: topic, docs: [], target: target,
            coverage: "complete", sources: [], due: due,
            snapshot: .init(revision: revision, currentRevision: revision, policyRef: policy))
        let needs = [BusinessReview.DecisionLog.Need(topic: topic, product: .Yomikaji, kind: .choice, read: false)]
        var log = BusinessReview.DecisionLog(scope: scope, complete: true, records: [], needs: needs, originals: [])
        if try row.optionalString("choice") != nil {
            let entry = try TaskDecisionReview.entry(row)
            let time = entry.decided.ISO8601Format()
            guard opened <= time, time <= instant else { throw ProductFailure.stale }
            let original = BusinessReview.Decision(id: token, scope: scope, task: request.task, target: target,
                revision: revision, policyRef: policy, topic: topic, value: entry.choice.rawValue,
                decidedBy: "owner", evidenceRef: token, reasonRef: "explicit-selection", impactRef: "local-review",
                reversible: true, validFrom: time, validUntil: entry.decided.addingTimeInterval(30 * 86400).ISO8601Format())
            log.records = [original]
            log.originals = [original]
        } else {
            let ticket = BusinessReview.Ticket(scope: scope, task: request.task, target: target, revision: revision,
                policyRef: policy, topic: topic, ids: [], due: request.due)
            log.presented = [.init(ticket: ticket, event: token, consumed: try row.string("notice") != "waiting",
                                   lastActivity: opened, attempts: 0, limit: 1, quietSeconds: 3600)]
        }
        return try log.review(request, now: instant, eligible: true)
    }

    private func read(_ record: TaskRecord, at now: Date) throws -> TaskDecisionReview {
        let epoch = try TaskReviewArchive.epoch(connection)
        let history = try connection.queryRows("""
            SELECT * FROM task_review_decisions WHERE task_id = ? AND choice IS NOT NULL ORDER BY seq DESC LIMIT 5
            """, parameters: [.integer(record.id)]).map(TaskDecisionReview.entry)
        guard let row = try activeRow(record.id), try row.string("policy") == Self.reviewPolicy else {
            return .init(token: nil, measurementEpoch: epoch, choice: nil, notice: nil, history: history)
        }
        let report = try check(row, task: record, at: now)
        let token = try row.string("token")
        if report.reused == [token], history.first?.id == token {
            return .init(token: token, measurementEpoch: epoch, choice: history.first?.choice, notice: nil, history: history)
        }
        if report.invalidated.contains(token) {
            return .init(token: nil, measurementEpoch: epoch, choice: nil, notice: nil, history: history)
        }
        guard report.open.count == 1, report.verify.isEmpty, try row.optionalString("choice") == nil,
              let notice = TaskDecisionReview.Notice(rawValue: try row.string("notice")) else {
            throw ProductFailure.uncertain
        }
        return .init(token: token, measurementEpoch: epoch, choice: nil, notice: notice, history: history)
    }

    private func open(_ record: TaskRecord, at now: Date) throws -> String {
        guard let project = record.projectID else { throw ProductFailure.invalid }
        let token = UUID().uuidString
        try connection.execute("UPDATE task_review_decisions SET active = 0 WHERE task_id = ? AND active = 1",
                               parameters: [.integer(record.id)])
        try connection.execute("""
            INSERT INTO task_review_decisions(token,task_id,revision,project_id,opened_at,policy) VALUES(?,?,?,?,?,?)
            """, parameters: [.text(token), .integer(record.id), .integer(record.mutationRevision),
                              .integer(project), .text(now.ISO8601Format()), .text(Self.reviewPolicy)])
        return token
    }

    func taskReview(_ task: ProjectBoardTask, begin: Bool, at now: Date) throws -> TaskDecisionReview {
        try connection.transaction {
            let record = try currentRecord(task, forUpdate: begin)
            let snapshot = try read(record, at: now)
            guard begin, snapshot.token == nil else { return snapshot }
            _ = try open(record, at: now)
            return try read(record, at: now)
        }
    }

    func saveReview(_ task: ProjectBoardTask, session: TaskDecisionReview, choice: TaskDecisionReview.Choice,
                    elapsedMS: Int64?, at now: Date) throws -> TaskDecisionReview {
        try connection.transaction {
            let record = try currentRecord(task)
            let current = try read(record, at: now)
            guard let token = session.token, token == current.token, session.choice == current.choice else {
                throw ProductFailure.stale
            }
            let time = now.ISO8601Format()
            // Clearing measurement also invalidates samples from open inspectors.
            let sample = session.measurementEpoch == current.measurementEpoch ? elapsedMS : nil
            let duration = sample.map(SQLiteValue.integer) ?? .null
            if current.choice == choice {
                // Pair only the first repeat. Later successes must not replace a missing or slower observation.
                try connection.execute("""
                    UPDATE task_review_decisions SET reused_at = ?, reuse_ms = ? WHERE token = ? AND reused_at IS NULL
                    """, parameters: [.text(time), duration, .text(token)])
            } else {
                let id = current.choice == nil ? token : try open(record, at: now)
                try connection.execute("""
                    UPDATE task_review_decisions SET choice = ?, decided_at = ?, initial_ms = ?, notice = 'muted'
                    WHERE token = ? AND active = 1 AND choice IS NULL
                    """, parameters: [.text(choice.rawValue), .text(time), duration, .text(id)])
                guard connection.numberOfChanges == 1 else { throw ProductFailure.stale }
            }
            return try read(record, at: now)
        }
    }

    func muteReview(_ task: ProjectBoardTask, session: TaskDecisionReview, at now: Date) throws -> TaskDecisionReview {
        try connection.transaction {
            let record = try currentRecord(task)
            guard let token = session.token, token == (try read(record, at: now)).token else { throw ProductFailure.stale }
            try connection.execute("""
                UPDATE task_review_decisions SET notice = 'muted'
                WHERE token = ? AND notice = 'waiting' AND choice IS NULL AND active = 1
                """, parameters: [.text(token)])
            guard connection.numberOfChanges == 1 else { throw ProductFailure.stale }
            return try read(record, at: now)
        }
    }

    package func reviewDestination(notificationID: String) throws -> TaskReviewDestination? {
        let prefix = "suisui-review-"
        guard notificationID.hasPrefix(prefix),
              let id = UUID(uuidString: String(notificationID.dropFirst(prefix.count))) else { return nil }
        let row = try connection.queryRows("""
            SELECT d.project_id, d.task_id FROM task_review_decisions d
            JOIN tasks t ON t.id = d.task_id AND t.project_id = d.project_id AND t.mutation_revision = d.revision
            JOIN projects p ON p.id = d.project_id
            WHERE d.token = ? AND d.policy = ? AND d.notice IN ('claimed','scheduled')
              AND d.active = 1 AND d.choice IS NULL AND p.status = 'active'
              AND t.status IN ('planned','next','backlog','open','in_progress','doing','active')
            """, parameters: [.text(id.uuidString), .text(Self.reviewPolicy)]).first
        return try row.map { TaskReviewDestination(projectID: try $0.int64("project_id"), taskID: try $0.int64("task_id")) }
    }

    /// One local reminder per tick. Reserve before crossing the OS boundary so an
    /// interrupted acknowledgement cannot cause a second delivery after relaunch.
    @discardableResult
    package func sendReviewReminder(settings: AppSettings, client: any NotificationClient, at now: Date,
                                    title: String = "Suisui", body: String = "A task review is waiting.") throws -> Bool {
        guard settings.notificationsEnabled else { return false }
        guard NotificationSchedulingPolicy.finalFireDate(proposed: now, kind: .fixedTime,
            preferences: settings.notificationPreferences, timeZone: settings.deadlineCalendar.timeZone) == now else {
            return false
        }
        let token: String? = try connection.transaction {
            let candidates = try connection.queryRows("""
                SELECT d.* FROM task_review_decisions d JOIN tasks t ON t.id = d.task_id
                JOIN projects p ON p.id = d.project_id AND p.id = t.project_id
                WHERE d.active = 1 AND d.choice IS NULL AND d.notice = 'waiting'
                  AND d.revision = t.mutation_revision AND p.status = 'active'
                  AND t.status IN ('planned','next','backlog','open','in_progress','doing','active')
                  AND d.policy = ? AND d.opened_at <= ? ORDER BY d.opened_at, d.seq LIMIT 32
                """, parameters: [.text(Self.reviewPolicy), .text(now.ISO8601Format())])
            for row in candidates {
                let record = try SQLiteTaskStore(connection: connection).get(id: row.int64("task_id"))
                let report = try check(row, task: record, at: now, timeZone: settings.timeZoneIdentifier)
                guard report.open.first?.attempt == 1, report.verify.isEmpty else { continue }
                let token = try row.string("token")
                try connection.execute("""
                    UPDATE task_review_decisions SET notice = 'claimed'
                    WHERE token = ? AND active = 1 AND choice IS NULL AND notice = 'waiting'
                    """, parameters: [.text(token)])
                if connection.numberOfChanges == 1 { return token }
            }
            return nil
        }
        guard let token else { return false }
        let identifier = "suisui-review-" + token
        func finish(_ state: String) throws -> Bool {
            try connection.transaction {
                try connection.execute("""
                    UPDATE task_review_decisions SET notice = ?
                    WHERE token = ? AND active = 1 AND choice IS NULL AND notice = 'claimed'
                    """, parameters: [.text(state), .text(token)])
                return connection.numberOfChanges == 1
            }
        }
        do {
            let receipt = try client.schedule(.init(title: title, body: body,
                scheduledAt: DeadlineDateParser.string(from: now), identifierHint: identifier))
            guard receipt.id == identifier else { throw ProductFailure.uncertain }
        } catch {
            _ = try finish("failed")
            throw error
        }
        guard try finish("scheduled") else {
            try client.cancel(id: identifier)
            return false
        }
        return true
    }
}
