import XCTest
@testable import SuisuiCore

final class TaskDecisionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let settings = AppSettings(notificationsEnabled: true, timeZoneIdentifier: "UTC")

    func fixture(_ path: String = ":memory:") throws -> (SQLiteConnection, SQLiteProjectBoardStore, ProjectBoardTask) {
        let db = try SQLiteConnection(path: path)
        try SQLiteMigrationRunner.migrate(connection: db, migrations: CoreMigrations.current)
        let store = SQLiteProjectBoardStore(connection: db)
        let project = try store.createProject(title: "Team")
        let task = try store.createTask(.init(projectID: project.id, title: "Private note", status: .planned))
        return (db, store, task)
    }

    func testReopenReuseAndReplaceWithoutGrantingApproval() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: url) }
        let path = url.appendingPathComponent("test.sqlite").path
        let (db, first, task) = try fixture(path)
        let opened = try first.taskReview(task, begin: true, at: now)
        XCTAssertNil(opened.choice)
        let saved = try first.saveReview(task, session: opened, choice: .scope, elapsedMS: 3200, at: now)
        XCTAssertEqual(saved.choice, .scope)
        let second = try SQLiteProjectBoardStore(path: path)
        let resumed = try second.taskReview(task, begin: true, at: now.addingTimeInterval(10))
        XCTAssertEqual(resumed.choice, .scope)
        XCTAssertThrowsError(try first.saveReview(task, session: opened, choice: .schedule, elapsedMS: 1, at: now))
        let reused = try second.saveReview(task, session: resumed, choice: .scope, elapsedMS: 1200, at: now.addingTimeInterval(20))
        XCTAssertEqual(reused.history.count, 1)
        XCTAssertEqual(reused.history.first?.savedMS, 2000)
        let report = try SuisuiCLIReadOnlyReporter(databaseURL: URL(fileURLWithPath: path)).statusLines()
        XCTAssertEqual(report.last, "paired review time, initial minus repeat (ms): 2000")
        XCTAssertFalse(report.joined().contains("Private note"))
        XCTAssertFalse(report.joined().contains(try XCTUnwrap(resumed.token)))
        let replaced = try first.saveReview(task, session: reused, choice: .schedule, elapsedMS: 500, at: now.addingTimeInterval(30))
        XCTAssertEqual(replaced.history.map(\.choice), [.schedule, .scope])
        XCTAssertNil(replaced.history.first?.savedMS)
        XCTAssertThrowsError(try second.saveReview(task, session: resumed, choice: .scope, elapsedMS: 1, at: now.addingTimeInterval(31)))
        XCTAssertEqual(try SQLiteTaskStore(connection: db).get(id: task.id).status, "planned")
        let expired = try second.taskReview(task, begin: true, at: now.addingTimeInterval(31 * 86400))
        XCTAssertNil(expired.choice)
        XCTAssertEqual(expired.history.count, 2)
    }

    func testDeniedMutedAndInterruptedRemindersAreNotRetried() throws {
        let (db, store, task) = try fixture()
        let first = try store.taskReview(task, begin: true, at: now)
        let later = now.addingTimeInterval(3800)
        let client = InMemoryNotificationClient()
        var quiet = settings
        quiet.notificationPreferences.quietHours = .init(enabled: true, startMinuteOfDay: 0, endMinuteOfDay: 1439)
        XCTAssertFalse(try store.sendReviewReminder(settings: quiet, client: client, at: later))
        XCTAssertThrowsError(try store.sendReviewReminder(settings: settings,
            client: InMemoryNotificationClient(authorizationStatus: .denied), at: later))
        XCTAssertEqual(try store.taskReview(task, begin: false, at: later).notice, .failed)
        XCTAssertFalse(try store.sendReviewReminder(settings: settings, client: client, at: later))
        try db.execute("UPDATE task_review_decisions SET notice = 'claimed'")
        XCTAssertFalse(try store.sendReviewReminder(settings: settings, client: client, at: later))
        let saved = try store.saveReview(task, session: first, choice: .scope, elapsedMS: nil, at: later)
        let repeated = try store.saveReview(task, session: saved, choice: .scope, elapsedMS: 1300, at: later)
        XCTAssertNil(repeated.history.first?.savedMS)
        let changed = try store.updateTask(id: task.id, .init(projectID: task.projectID, title: "Different"))
        let next = try store.taskReview(changed, begin: true, at: later)
        XCTAssertNil(next.choice)
        XCTAssertEqual(try store.muteReview(changed, session: next, at: later).notice, .muted)
        XCTAssertFalse(try store.sendReviewReminder(settings: settings, client: client, at: later.addingTimeInterval(4000)))
        XCTAssertTrue(try client.listScheduled().isEmpty)
    }

    func testClearingTimingAlsoDiscardsAnInFlightSample() throws {
        let (_, store, task) = try fixture()
        let session = try store.taskReview(task, begin: true, at: now)
        try store.clearReviewMeasurements()
        let saved = try store.saveReview(task, session: session, choice: .scope, elapsedMS: 1000, at: now)
        XCTAssertEqual(saved.choice, .scope)
        XCTAssertNil(saved.history.first?.initialMS)
    }

    func testChangeAndDeleteInvalidateOpenQuestions() throws {
        let (db, store, task) = try fixture()
        let first = try store.taskReview(task, begin: true, at: now)
        let changed = try store.updateTask(id: task.id, .init(projectID: task.projectID, title: "Changed"))
        XCTAssertThrowsError(try store.saveReview(task, session: first, choice: .scope, elapsedMS: nil, at: now))
        let client = InMemoryNotificationClient()
        XCTAssertEqual(try store.sendReviewReminder(settings: settings, client: client, at: now.addingTimeInterval(4000)), false)
        let session = try store.taskReview(changed, begin: true, at: now)
        XCTAssertNil(session.choice)
        XCTAssertNotEqual(first.token, session.token)
        try store.deleteTask(id: task.id)
        XCTAssertTrue(try db.queryRows("SELECT * FROM task_review_decisions").isEmpty)
    }

    @MainActor
    func testUndoRestoresHistoryOnlyAndRespectsDeletionOfLocalTiming() async throws {
        for clear in [false, true] {
            let (_, store, task) = try fixture()
            let board = ProjectBoardViewModel(store: store)
            board.load()
            board.selectedProjectID = task.projectID
            board.selectedTaskID = task.id
            let first = try await board.reviewTask(task, begin: true)
            let saved = try await board.reviewTask(task, saving: .scope, session: first, elapsedMS: 1000)
            _ = try await board.reviewTask(task, saving: .scope, session: saved, elapsedMS: 1500)
            XCTAssertNil(board.taskAutomationReviewDecision)
            board.deleteSelectedTask()
            if clear { try store.clearReviewMeasurements() }
            board.undoLastBoardOperation()
            let restored = try XCTUnwrap(board.selectedTask)
            XCTAssertNotEqual(task.id, restored.id)
            let review = try await board.reviewTask(restored)
            XCTAssertNil(review.choice)
            XCTAssertNil(review.notice)
            XCTAssertEqual(review.history.first?.choice, .scope)
            XCTAssertEqual(review.history.first?.savedMS, clear ? nil : -500)
            let completed = try store.moveTask(id: restored.id, to: .done)
            let closed = try await board.reviewTask(completed)
            XCTAssertEqual(closed.history.count, 1)
            XCTAssertThrowsError(try store.taskReview(completed, begin: true, at: Date()))
        }
    }

    func testPriorPolicyRetainsOnlyHistoryAndReceiptIsNotReplayable() throws {
        let (db, store, task) = try fixture()
        let prompt = try store.taskReview(task, begin: true, at: now)
        _ = try store.saveReview(task, session: prompt, choice: .schedule, elapsedMS: nil, at: now)
        try db.execute("UPDATE task_review_decisions SET policy = 'obsolete'")
        let snapshot = try store.taskReview(task, begin: true, at: now.addingTimeInterval(10))
        XCTAssertEqual(snapshot.history.first?.choice, .schedule)
        XCTAssertNil(snapshot.choice)
        XCTAssertNotEqual(snapshot.token, prompt.token)
    }

    func testDateOnlyDeadlineUsesSettingsTimeZone() throws {
        let (_, store, task) = try fixture()
        let dated = try store.updateTask(id: task.id, .init(projectID: task.projectID, title: task.title, dueAt: "2027-02-01"))
        let start = try Date("2027-01-31T14:45:00Z", strategy: .iso8601)
        let client = InMemoryNotificationClient()
        _ = try store.taskReview(dated, begin: true, at: start)
        var config = settings
        config.timeZoneIdentifier = "Asia/Tokyo"
        XCTAssertFalse(try store.sendReviewReminder(settings: config, client: client, at: start))
        XCTAssertTrue(try store.sendReviewReminder(settings: config, client: client, at: start.addingTimeInterval(901)))
    }

    func testNotificationsAreBoundedAndDoNotResolveTheQuestion() throws {
        let (_, store, task) = try fixture()
        let client = InMemoryNotificationClient()
        func tick(_ delay: Double, _ enabled: Bool = true) throws -> Bool {
            var config = settings
            config.notificationsEnabled = enabled
            return try store.sendReviewReminder(settings: config, client: client, at: now.addingTimeInterval(delay))
        }
        XCTAssertNil(try store.taskReview(task, begin: false, at: now).token)
        XCTAssertFalse(try tick(5000))
        let first = try store.taskReview(task, begin: true, at: now)
        XCTAssertFalse(try tick(300))
        XCTAssertFalse(try tick(3600, false))
        XCTAssertTrue(try tick(3600))
        XCTAssertFalse(try tick(8000))
        let scheduled = try client.listScheduled()
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertFalse(String(describing: scheduled).contains(task.title))
        let id = try XCTUnwrap(scheduled.first?.id)
        let target = try XCTUnwrap(store.reviewDestination(notificationID: id))
        XCTAssertEqual(target.projectID, task.projectID)
        XCTAssertEqual(target.taskID, task.id)
        XCTAssertNil(try store.reviewDestination(notificationID: "suisui-review-other"))
        let session = try store.taskReview(task, begin: true, at: now.addingTimeInterval(8001))
        XCTAssertEqual(session.token, first.token)
        XCTAssertNil(session.choice)
        _ = try store.saveReview(task, session: session, choice: .scope, elapsedMS: nil, at: now.addingTimeInterval(8002))
        XCTAssertNil(try store.reviewDestination(notificationID: id))
        XCTAssertFalse(try tick(10000))
    }
}
