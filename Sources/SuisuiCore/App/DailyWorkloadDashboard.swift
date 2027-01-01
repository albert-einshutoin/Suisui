import Foundation

public struct DailyWorkloadProjectContribution: Identifiable, Equatable, Sendable {
    public var id: Int64 { projectID }
    public var projectID: Int64
    public var projectTitle: String
    public var tasks: [ProjectBoardTask]
    public var openTaskCount: Int
    public var doneTaskCount: Int
    public var blockedTaskCount: Int

    public init(
        projectID: Int64,
        projectTitle: String,
        tasks: [ProjectBoardTask],
        openTaskCount: Int,
        doneTaskCount: Int,
        blockedTaskCount: Int
    ) {
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.tasks = tasks
        self.openTaskCount = openTaskCount
        self.doneTaskCount = doneTaskCount
        self.blockedTaskCount = blockedTaskCount
    }
}

public struct DailyWorkloadDay: Identifiable, Equatable, Sendable {
    public var id: String { dateKey }
    public var date: Date
    public var dateKey: String
    public var totalTaskCount: Int
    public var openTaskCount: Int
    public var inProgressTaskCount: Int
    public var blockedTaskCount: Int
    public var doneTaskCount: Int
    public var overdueTaskCount: Int
    public var progress: Double
    public var projectContributions: [DailyWorkloadProjectContribution]

    public init(
        date: Date,
        dateKey: String,
        totalTaskCount: Int,
        openTaskCount: Int,
        inProgressTaskCount: Int,
        blockedTaskCount: Int,
        doneTaskCount: Int,
        overdueTaskCount: Int,
        progress: Double,
        projectContributions: [DailyWorkloadProjectContribution]
    ) {
        self.date = date
        self.dateKey = dateKey
        self.totalTaskCount = totalTaskCount
        self.openTaskCount = openTaskCount
        self.inProgressTaskCount = inProgressTaskCount
        self.blockedTaskCount = blockedTaskCount
        self.doneTaskCount = doneTaskCount
        self.overdueTaskCount = overdueTaskCount
        self.progress = progress
        self.projectContributions = projectContributions
    }

    /// Text-first workload summary for day cells. Schedule keeps icon cues
    /// alongside this label so status is never color-only.
    public var loadLabel: String {
        if totalTaskCount == 0 {
            return String(localized: "Open day")
        }
        if overdueTaskCount > 0 {
            return String(
                format: String(localized: "%d open, %d overdue"),
                openTaskCount,
                overdueTaskCount
            )
        }
        if blockedTaskCount > 0 {
            return String(
                format: String(localized: "%d open, %d blocked"),
                openTaskCount,
                blockedTaskCount
            )
        }
        return String(format: String(localized: openTaskCount == 1 ? "%d open task" : "%d open tasks"), openTaskCount)
    }
}

public struct DailyWorkloadOverview: Equatable, Sendable {
    public var days: [DailyWorkloadDay]
    public var unscheduledTasks: [ProjectBoardTask]
    public var inboxUntriagedCount: Int

    public var inProgressTaskCount: Int {
        days.reduce(0) { $0 + $1.inProgressTaskCount }
    }

    public var blockedTaskCount: Int {
        days.reduce(0) { $0 + $1.blockedTaskCount }
    }

    public var missedTaskCount: Int {
        days.reduce(0) { $0 + $1.overdueTaskCount }
    }

    public var attentionSignalCount: Int {
        // Inbox captures stay out of committed workload progress, but they are
        // still attention signals because untriaged intake is how work gets lost.
        missedTaskCount + blockedTaskCount + unscheduledTasks.count + inboxUntriagedCount
    }

    public init(
        days: [DailyWorkloadDay],
        unscheduledTasks: [ProjectBoardTask],
        inboxUntriagedCount: Int
    ) {
        self.days = days
        self.unscheduledTasks = unscheduledTasks
        self.inboxUntriagedCount = inboxUntriagedCount
    }
}

enum DailyWorkloadDashboardBuilder {
    static func overview(
        from snapshot: ProjectBoardSnapshot,
        around referenceDate: Date,
        calendar inputCalendar: Calendar,
        visibleDayCount: Int
    ) -> DailyWorkloadOverview {
        let activeProjects = snapshot.projects.filter { project in
            !project.isArchived && !project.isCompleted
        }
        let inboxProjects = activeProjects.filter(isInboxProject)
        let committedProjects = activeProjects.filter { !isInboxProject($0) }
        return overview(
            committedProjects: committedProjects,
            inboxUntriagedCount: inboxProjects.flatMap(\.tasks).filter { $0.status != .done }.count,
            around: referenceDate,
            calendar: inputCalendar,
            visibleDayCount: visibleDayCount
        )
    }

    static func overview(
        committedProjects: [ProjectBoardProject],
        inboxUntriagedCount: Int,
        around referenceDate: Date,
        calendar inputCalendar: Calendar,
        visibleDayCount: Int
    ) -> DailyWorkloadOverview {
        let calendar = inputCalendar
        let dayStarts = visibleDayStarts(
            around: referenceDate,
            calendar: calendar,
            visibleDayCount: visibleDayCount
        )
        let referenceDayStart = calendar.dateInterval(of: .day, for: referenceDate)?.start ?? referenceDate

        let dates = WorkDates(calendar: calendar)
        let scheduled = committedProjects.map { project in
            let tasks = project.tasks.compactMap { task in
                dates.due(task.dueAt).map { (task: task, due: $0) }
            }
            return (project: project, tasks: tasks)
        }
        let days = dayStarts.map { dayStart in
            day(
                for: dayStart,
                referenceDayStart: referenceDayStart,
                projects: scheduled,
                dateKey: dates.dayKey(dayStart),
                calendar: calendar
            )
        }

        return DailyWorkloadOverview(
            days: days,
            unscheduledTasks: unscheduledTasks(from: committedProjects),
            // Inbox captures are intake, not committed workload. Keeping them as a
            // separate triage count preserves Catch Up semantics and prevents raw
            // voice notes from diluting daily progress percentages.
            inboxUntriagedCount: inboxUntriagedCount
        )
    }

    private static func day(
        for dayStart: Date,
        referenceDayStart: Date,
        projects: [(project: ProjectBoardProject, tasks: [(task: ProjectBoardTask, due: Date)])],
        dateKey: String,
        calendar: Calendar
    ) -> DailyWorkloadDay {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        var overdueTaskCount = 0
        let contributions = projects.compactMap { project, scheduled -> DailyWorkloadProjectContribution? in
            let entries = scheduled.filter { $0.due >= dayStart && $0.due < dayEnd }
            guard !entries.isEmpty else { return nil }
            overdueTaskCount += entries.count { $0.task.status != .done && $0.due < referenceDayStart }
            let tasks = entries.sorted { lhs, rhs in
                if lhs.task.priority != rhs.task.priority {
                    return lhs.task.priority.sortRank < rhs.task.priority.sortRank
                }
                return lhs.due == rhs.due ? lhs.task.id > rhs.task.id : lhs.due < rhs.due
            }.map(\.task)
            return DailyWorkloadProjectContribution(
                projectID: project.id,
                projectTitle: project.title,
                tasks: tasks,
                openTaskCount: tasks.filter { $0.status != .done }.count,
                doneTaskCount: tasks.filter { $0.status == .done }.count,
                blockedTaskCount: tasks.filter { $0.status == .blocked }.count
            )
        }
        .sorted { lhs, rhs in
            lhs.projectTitle.localizedStandardCompare(rhs.projectTitle) == .orderedAscending
        }
        let tasks = contributions.flatMap(\.tasks)
        let totalTaskCount = tasks.count
        let doneTaskCount = tasks.filter { $0.status == .done }.count
        let openTaskCount = totalTaskCount - doneTaskCount

        return DailyWorkloadDay(
            date: dayStart,
            dateKey: dateKey,
            totalTaskCount: totalTaskCount,
            openTaskCount: openTaskCount,
            inProgressTaskCount: tasks.filter { $0.status == .inProgress }.count,
            blockedTaskCount: tasks.filter { $0.status == .blocked }.count,
            doneTaskCount: doneTaskCount,
            overdueTaskCount: overdueTaskCount,
            progress: totalTaskCount == 0 ? 0 : Double(doneTaskCount) / Double(totalTaskCount),
            projectContributions: contributions
        )
    }

    private static func visibleDayStarts(
        around referenceDate: Date,
        calendar: Calendar,
        visibleDayCount: Int
    ) -> [Date] {
        let count = max(1, visibleDayCount)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: referenceDate)?.start
        let firstDay = weekStart ?? calendar.dateInterval(of: .day, for: referenceDate)?.start ?? referenceDate
        return (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: firstDay)
        }
    }

    private static func unscheduledTasks(from projects: [ProjectBoardProject]) -> [ProjectBoardTask] {
        projects
            .flatMap(\.tasks)
            .filter { task in
                task.status != .done && task.dueAt == nil
            }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority.sortRank < rhs.priority.sortRank }
                return lhs.id > rhs.id
            }
    }

    private static func isInboxProject(_ project: ProjectBoardProject) -> Bool {
        LocalPlanningPolicy.isInboxProject(project)
    }
}
