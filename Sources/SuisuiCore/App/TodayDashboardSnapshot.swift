import Foundation

public struct TodayDashboardHeaderSnapshot: Equatable, Sendable {
    public let title: String
    public let greeting: String
    public let taskCount: Int
    public let scheduledTaskCount: Int

    public init(title: String, greeting: String, taskCount: Int = 0, scheduledTaskCount: Int = 0) {
        self.title = title
        self.greeting = greeting
        self.taskCount = taskCount
        self.scheduledTaskCount = scheduledTaskCount
    }
}

public struct TodayTaskRowSnapshot: Equatable, Sendable {
    public let taskID: Int64
    public let title: String
    public let projectTitle: String
    public let priorityLabel: String
    public let timeLabel: String?

    public init(taskID: Int64, title: String, projectTitle: String, priorityLabel: String, timeLabel: String?) {
        self.taskID = taskID
        self.title = title
        self.projectTitle = projectTitle
        self.priorityLabel = priorityLabel
        self.timeLabel = timeLabel
    }
}

public struct TodayWeeklyScheduleSnapshot: Equatable, Sendable {
    public let scheduledTaskCount: Int
    public let unscheduledTaskCount: Int
    public let dayCount: Int
    public let rows: [TodayWeeklyScheduleRow]

    public init(
        scheduledTaskCount: Int,
        unscheduledTaskCount: Int,
        dayCount: Int,
        rows: [TodayWeeklyScheduleRow] = []
    ) {
        self.scheduledTaskCount = scheduledTaskCount
        self.unscheduledTaskCount = unscheduledTaskCount
        self.dayCount = dayCount
        self.rows = rows
    }
}

/// A presentation-ready scheduled block. Keep source dates and duration
/// numeric so UI can use its locale-aware duration formatter without parsing.
public struct TodayWeeklyScheduleRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let taskID: Int64
    public let title: String
    public let dateLabel: String
    public let timeLabel: String
    public let durationMinutes: Int?

    public init(
        id: String,
        taskID: Int64,
        title: String,
        dateLabel: String,
        timeLabel: String,
        durationMinutes: Int?
    ) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.dateLabel = dateLabel
        self.timeLabel = timeLabel
        self.durationMinutes = durationMinutes
    }
}

public struct TodayDashboardSnapshot: Equatable, Sendable {
    public let header: TodayDashboardHeaderSnapshot
    public let weather: TodayWeatherSnapshot
    public let integrations: TodayIntegrationsSnapshot
    public let externalActivity: TodayExternalActivityModel
    public let tasks: [TodayTaskRowSnapshot]
    public let workload: TodayWorkloadSnapshot
    public let weeklySchedule: TodayWeeklyScheduleSnapshot

    public init(
        header: TodayDashboardHeaderSnapshot,
        weather: TodayWeatherSnapshot,
        integrations: TodayIntegrationsSnapshot,
        externalActivity: TodayExternalActivityModel = .empty,
        tasks: [TodayTaskRowSnapshot],
        workload: TodayWorkloadSnapshot,
        weeklySchedule: TodayWeeklyScheduleSnapshot
    ) {
        self.header = header
        self.weather = weather
        self.integrations = integrations
        self.externalActivity = externalActivity
        self.tasks = tasks
        self.workload = workload
        self.weeklySchedule = weeklySchedule
    }
}

public enum TodayDashboardSnapshotBuilder {
    public static func make(
        today: TodayWorkflowSnapshot,
        schedule: ProjectBoardScheduleReadModel,
        projectTitlesByTaskID: [Int64: String],
        displayName: String,
        dailyCapacityMinutes: Int,
        now: Date,
        calendar: Calendar,
        locale: Locale = .autoupdatingCurrent,
        weatherState: TodayWeatherState = .notConfigured,
        integrationsState: TodayIntegrationStates = .notConfigured
    ) -> TodayDashboardSnapshot {
        let tasks = today.plan.tasks.map { task in
            TodayTaskRowSnapshot(
                taskID: task.id,
                title: task.title,
                projectTitle: projectTitlesByTaskID[task.id] ?? "",
                priorityLabel: localized(task.priority.label, locale: locale),
                timeLabel: task.todayDueDisplayLabel(on: now, calendar: calendar, locale: locale)
            )
        }
        let weeklyScheduledTaskCount = Set(schedule.weeklyCockpit.days.flatMap(\.blocks).map(\.task.id)).count
        let todayScheduledTaskCount = Set(
            schedule.weeklyCockpit.days
                .filter { calendar.isDate($0.date, inSameDayAs: now) }
                .flatMap(\.blocks)
                .map(\.task.id)
        ).count
        let weeklyScheduleRows = weeklyScheduleRows(
            from: schedule.weeklyCockpit,
            calendar: calendar,
            locale: locale
        )
        let integrations = TodayIntegrationSnapshotBuilder.make(
            states: integrationsState,
            now: now,
            calendar: calendar,
            locale: locale
        )

        return TodayDashboardSnapshot(
            header: TodayDashboardHeaderSnapshot(
                title: dateTitle(for: now, calendar: calendar, locale: locale),
                greeting: greeting(displayName: displayName, now: now, calendar: calendar, locale: locale),
                taskCount: tasks.count,
                scheduledTaskCount: todayScheduledTaskCount
            ),
            weather: TodayWeatherSnapshotBuilder.make(
                state: weatherState,
                now: now,
                calendar: calendar,
                locale: locale
            ),
            integrations: integrations,
            externalActivity: TodayExternalActivityModelBuilder.make(integrations: integrations),
            tasks: tasks,
            workload: TodayWorkloadSnapshotBuilder.make(
                timeBlocks: today.plan.timeBlocks,
                focusTaskID: today.plan.recommendedTask?.id,
                capacityMinutes: dailyCapacityMinutes == 0 ? AppSettings.default.dailyWorkCapacityMinutes : dailyCapacityMinutes,
                plannedTaskCount: tasks.count
            ),
            weeklySchedule: TodayWeeklyScheduleSnapshot(
                scheduledTaskCount: weeklyScheduledTaskCount,
                unscheduledTaskCount: schedule.unscheduledTasks.count,
                dayCount: schedule.weeklyCockpit.days.count,
                rows: weeklyScheduleRows
            )
        )
    }

    private static func weeklyScheduleRows(
        from cockpit: WeeklyScheduleCockpit,
        calendar: Calendar,
        locale: Locale
    ) -> [TodayWeeklyScheduleRow] {
        cockpit.days.flatMap { day in
            day.blocks.map { block in
                TodayWeeklyScheduleRow(
                    id: block.id,
                    taskID: block.task.id,
                    title: block.task.title,
                    dateLabel: SuisuiTimestampDisplay.formatted(
                        day.date,
                        template: "EEEMMMd",
                        calendar: calendar,
                        locale: locale
                    ),
                    // Date-only work has no clock time; the cockpit model stays locale-free.
                    timeLabel: block.isAllDay ? localized("All day", locale: locale) : block.timeLabel,
                    durationMinutes: durationMinutes(startAt: block.startAt, endAt: block.endAt)
                )
            }
        }
    }

    private static func durationMinutes(startAt: Date?, endAt: Date?) -> Int? {
        guard let startAt, let endAt else { return nil }
        let seconds = endAt.timeIntervalSince(startAt)
        guard seconds > 0 else { return nil }
        return Int(seconds / 60)
    }

    private static func greeting(displayName: String, now: Date, calendar: Calendar, locale: Locale) -> String {
        let hour = calendar.component(.hour, from: now)
        let salutation = hour < 12 ? localized("Good morning", locale: locale) : hour < 18 ? localized("Good afternoon", locale: locale) : localized("Good evening", locale: locale)
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? salutation : String(format: localized("%@, %@", locale: locale), salutation, name)
    }

    private static func dateTitle(for date: Date, calendar: Calendar, locale: Locale) -> String {
        SuisuiTimestampDisplay.formatted(
            date,
            template: "EEEEMMMd",
            calendar: calendar,
            locale: locale
        )
    }

    private static func localized(_ key: String, locale: Locale) -> String {
        let language = locale.identifier.hasPrefix("ja") ? "ja" : "en"
        let bundle = Bundle.module.url(forResource: language, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? .module
        return String(localized: String.LocalizationValue(key), bundle: bundle, locale: locale)
    }
}
