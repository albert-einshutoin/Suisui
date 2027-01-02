import XCTest
@testable import SuisuiCore

final class TodayDashboardSnapshotTests: XCTestCase {
    func testProjectsTodayPlanIntoDisplayRowsAndWorkload() throws {
        let calendar = fixedCalendar()
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T09:30:00Z"))
        let blocker = task(id: 1, title: "Unblock release", status: .blocked, priority: .high, dueAt: "2026-08-08")
        let focus = task(id: 2, title: "Write notes", priority: .medium, dueAt: "2026-08-09T14:00:00Z")
        let today = workflowSnapshot(tasks: [blocker, focus])

        let snapshot = TodayDashboardSnapshotBuilder.make(
            today: today,
            schedule: .empty,
            displayName: "Shuto",
            dailyCapacityMinutes: 360,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(snapshot.header.title, "Sunday, Aug 9")
        XCTAssertEqual(snapshot.header.greeting, "Good morning, Shuto")
        XCTAssertEqual(snapshot.header.taskCount, 2)
        XCTAssertEqual(snapshot.header.scheduledTaskCount, 0)
        let english = Locale(identifier: "en_US")
        XCTAssertTrue(
            blocker.todayDueDisplayLabel(on: now, calendar: calendar, locale: english)?.hasPrefix("Overdue ") == true
        )
        XCTAssertEqual(focus.todayDueDisplayLabel(on: now, calendar: calendar, locale: english), "Today 14:00")
        XCTAssertEqual(snapshot.workload.plannedTaskCount, 2)
        XCTAssertEqual(snapshot.workload.dailyCapacityMinutes, 360)
    }

    func testProjectsInjectedCalendarAndSlackStatesIntoOneDashboardSnapshot() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T09:30:00Z"))
        let snapshot = TodayDashboardSnapshotBuilder.make(
            today: workflowSnapshot(tasks: []),
            schedule: .empty,
            displayName: "",
            dailyCapacityMinutes: 480,
            now: now,
            calendar: fixedCalendar(),
            locale: Locale(identifier: "en_US"),
            integrationsState: TodayIntegrationStates(
                calendar: .syncing,
                slack: .synced(lastSyncedAt: now, itemCount: 2)
            )
        )

        XCTAssertEqual(snapshot.integrations.calendar.state, .syncing)
        XCTAssertEqual(snapshot.integrations.calendar.detail, "Syncing")
        XCTAssertEqual(snapshot.integrations.slack.state, .synced(lastSyncedAt: now, itemCount: 2))
        XCTAssertTrue(snapshot.integrations.slack.accessibilityLabel.contains("2 items synced"))
    }

    func testLocaleCalendarAndGreetingBoundariesAreExplicit() throws {
        let utc = fixedCalendar()
        let tokyo = calendar(timeZone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T15:30:00Z"))
        let due = task(id: 1, title: "Due", priority: .medium, dueAt: "2026-08-08")

        let english = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: [due]), schedule: .empty, displayName: "Suisui", dailyCapacityMinutes: 480, now: now, calendar: utc, locale: Locale(identifier: "en_US"))
        let japanese = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: [due]), schedule: .empty, displayName: "Suisui", dailyCapacityMinutes: 480, now: now, calendar: tokyo, locale: Locale(identifier: "ja_JP"))
        let noon = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: []), schedule: .empty, displayName: "", dailyCapacityMinutes: 480, now: try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T12:00:00Z")), calendar: utc, locale: Locale(identifier: "en_US"))
        let evening = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: []), schedule: .empty, displayName: "", dailyCapacityMinutes: 480, now: try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T18:00:00Z")), calendar: utc, locale: Locale(identifier: "en_US"))

        XCTAssertEqual(english.header.title, "Sunday, Aug 9")
        XCTAssertEqual(japanese.header.title, "8月10日 月曜日")
        XCTAssertTrue(
            due.todayDueDisplayLabel(on: now, calendar: tokyo, locale: Locale(identifier: "ja_JP"))?.contains("8月") == true
        )
        XCTAssertEqual(noon.header.greeting, "Good afternoon")
        XCTAssertEqual(evening.header.greeting, "Good evening")
        XCTAssertTrue(japanese.header.greeting.contains("Suisui"))
    }

    func testHeaderCountsOnlyTodaysScheduledWork() throws {
        let calendar = fixedCalendar()
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T09:30:00Z"))
        let todayTask = task(id: 1, title: "Design review", priority: .high, dueAt: nil)
        let tomorrowTask = task(id: 2, title: "Ship notes", priority: .medium, dueAt: nil)
        let todayWorkload = DailyWorkloadDay(date: now, dateKey: "2026-08-09", totalTaskCount: 1, openTaskCount: 1, inProgressTaskCount: 0, blockedTaskCount: 0, doneTaskCount: 0, overdueTaskCount: 0, progress: 0, projectContributions: [])
        let tomorrow = now.addingTimeInterval(86_400)
        let tomorrowWorkload = DailyWorkloadDay(date: tomorrow, dateKey: "2026-08-10", totalTaskCount: 1, openTaskCount: 1, inProgressTaskCount: 0, blockedTaskCount: 0, doneTaskCount: 0, overdueTaskCount: 0, progress: 0, projectContributions: [])
        let todayBlock = WeeklyScheduleBlock(id: "today", dayKey: "2026-08-09", task: todayTask, projectTitle: "Suisui", source: .scheduleDraft, startAt: now.addingTimeInterval(1_800), endAt: now.addingTimeInterval(4_500), timeLabel: "10:00–10:45")
        let tomorrowBlock = WeeklyScheduleBlock(id: "tomorrow", dayKey: "2026-08-10", task: tomorrowTask, projectTitle: "Suisui", source: .scheduleDraft, startAt: tomorrow.addingTimeInterval(1_800), endAt: tomorrow.addingTimeInterval(3_600), timeLabel: "10:00–10:30")
        let todayDay = WeeklyScheduleDay(date: now, dateKey: "2026-08-09", workload: todayWorkload, blocks: [todayBlock], reminderProposalCount: 0, loadLevel: .open)
        let tomorrowDay = WeeklyScheduleDay(date: tomorrow, dateKey: "2026-08-10", workload: tomorrowWorkload, blocks: [tomorrowBlock], reminderProposalCount: 0, loadLevel: .open)
        let schedule = ProjectBoardScheduleReadModel(
            workloadOverview: DailyWorkloadOverview(days: [todayWorkload, tomorrowWorkload], unscheduledTasks: [], inboxUntriagedCount: 0),
            weeklyCockpit: WeeklyScheduleCockpit(days: [todayDay, tomorrowDay], unscheduledTasks: [], agendaDay: todayDay, focusForecast: WeeklyScheduleFocusForecast(state: .open, overloadedDayKeys: [], heavyDayKeys: [], reminderProposalCount: 0)),
            unscheduledTasks: []
        )

        let snapshot = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: [todayTask]), schedule: schedule, displayName: "", dailyCapacityMinutes: 480, now: now, calendar: calendar, locale: Locale(identifier: "en_US"))

        XCTAssertEqual(snapshot.header.scheduledTaskCount, 1)
    }

    func testJapaneseLocalizesGreetingPriorityAndOverdueLabel() throws {
        let calendar = fixedCalendar()
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T09:30:00Z"))
        let highTask = task(id: 1, title: "Suisui", priority: .high, dueAt: nil)
        let overdue = task(id: 2, title: "期限", priority: .low, dueAt: "2026-08-08")
        let empty = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: []), schedule: .empty, displayName: "Suisui", dailyCapacityMinutes: 480, now: now, calendar: calendar, locale: Locale(identifier: "ja_JP"))
        let fallback = TodayDashboardSnapshotBuilder.make(today: workflowSnapshot(tasks: [highTask]), schedule: .empty, displayName: "", dailyCapacityMinutes: 480, now: now, calendar: calendar, locale: Locale(identifier: "ja_JP"))

        XCTAssertEqual(empty.header.greeting, "Suisui、おはようございます")
        XCTAssertEqual(fallback.header.taskCount, 1)
        XCTAssertEqual(overdue.todayDueDisplayLabel(on: now, calendar: calendar, locale: Locale(identifier: "ja_JP")), "期限超過 8月8日")
    }

    func testZeroDataHasSafeDefaults() throws {
        let calendar = fixedCalendar()
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T09:30:00Z"))

        let snapshot = TodayDashboardSnapshotBuilder.make(
            today: workflowSnapshot(tasks: []),
            schedule: .empty,
            displayName: "   ",
            dailyCapacityMinutes: 0,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(snapshot.header.greeting, "Good morning")
        XCTAssertEqual(snapshot.header.taskCount, 0)
        XCTAssertEqual(snapshot.workload.plannedTaskCount, 0)
        XCTAssertEqual(snapshot.workload.dailyCapacityMinutes, 480)
    }

    func testDashboardCarriesTheWeatherProjectionWithoutNetworkAccess() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-09T10:30:00Z"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let snapshot = TodayDashboardSnapshotBuilder.make(
            today: workflowSnapshot(tasks: []),
            schedule: .empty,
            displayName: "",
            dailyCapacityMinutes: 480,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en"),
            weatherState: .available(temperatureCelsius: 22, location: "Tokyo", updatedAt: now)
        )

        XCTAssertEqual(snapshot.weather.title, "Tokyo · 22°C")
        XCTAssertEqual(snapshot.weather.accessibilityLabel, "Weather: Tokyo, 22°C. Updated 10:30.")
    }

    private func workflowSnapshot(
        tasks: [ProjectBoardTask]
    ) -> TodayWorkflowSnapshot {
        TodayWorkflowSnapshot(
            plan: TodayWorkflowPlan(
                tasks: tasks,
                overdueCount: 0,
                dueTodayCount: 0,
                recommendedTask: nil,
                recommendationReason: "",
                timeBlocks: []
            ),
            assistantContext: TodayAssistantRailContext(
                source: .empty,
                task: nil,
                projectTitle: "",
                nextActionTitle: "",
                nextActionReason: "",
                nextBlockLabel: nil,
                notes: "",
                subtaskSummary: "",
                reminderSummary: ""
            ),
            recommendationChips: [],
            dailyPlanningReviewPreview: nil
        )
    }

    private func task(id: Int64, title: String, status: ProjectTaskStatus = .planned, priority: ProjectTaskPriority, dueAt: String?) -> ProjectBoardTask {
        ProjectBoardTask(id: id, projectID: 1, title: title, detail: "", status: status, priority: priority, dueAt: dueAt)
    }

    private func fixedCalendar() -> Calendar {
        calendar(timeZone: try! XCTUnwrap(TimeZone(secondsFromGMT: 0)))
    }

    private func calendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
