import XCTest
@testable import SuisuiCore

final class WorkManagementProjectionTests: XCTestCase {
    func testWorkloadKeepsLocalDayAndPriorityAcrossSpringForward() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        calendar.firstWeekday = 1
        let monday = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-09T07:00:00Z"))
        let project = project([
            task(1, due: "2026-03-08"),
            task(2, due: "2026-03-08T08:00:00Z"),
            task(3, due: "2026-03-09T06:59:59Z", priority: .high),
            task(4, due: "2026-03-09T07:00:00Z"),
            task(5, due: "invalid"),
            task(6, due: nil)
        ])
        let overview = DailyWorkloadDashboardBuilder.overview(
            committedProjects: [project], inboxUntriagedCount: 0,
            around: monday, calendar: calendar, visibleDayCount: 2
        )

        XCTAssertEqual(overview.days.map(\.dateKey), ["2026-03-08", "2026-03-09"])
        XCTAssertEqual(overview.days.map(\.overdueTaskCount), [3, 0])
        XCTAssertEqual(overview.days.map { $0.projectContributions.flatMap(\.tasks).map(\.id) }, [[3, 2, 1], [4]])
        XCTAssertEqual(overview.unscheduledTasks.map(\.id), [6])
    }

    func testPortfolioSeparatesEarliestDeadlineFromBlockedNextAction() throws {
        let tasks = [
            task(1, due: "2026-03-08"), task(2, due: "2026-03-08T00:00:00Z"),
            task(3, due: nil, status: .blocked), task(4, due: "invalid", status: .blocked)
        ]
        let summary = try XCTUnwrap(WorkManagementAnalyticsBuilder.projectPortfolioSummaries(
            projects: [project(tasks)], on: Date(timeIntervalSince1970: 1_800_000_000),
            calendar: Calendar(identifier: .gregorian)
        ).first)
        XCTAssertEqual(summary.nextDueAt, tasks[1].dueAt)
        XCTAssertEqual(summary.nextActionTitle, tasks[3].title)
        XCTAssertEqual(summary.overdueTaskCount, 2)
    }

    private func project(_ tasks: [ProjectBoardTask]) -> ProjectBoardProject {
        ProjectBoardProject(id: 1, title: "Work", subtitle: "", columns: [.init(status: .planned, tasks: tasks)])
    }

    private func task(
        _ id: Int64, due: String?, priority: ProjectTaskPriority = .medium, status: ProjectTaskStatus = .planned
    ) -> ProjectBoardTask {
        ProjectBoardTask(id: id, projectID: 1, title: "Task \(id)", detail: "", status: status, priority: priority, dueAt: due)
    }
}
