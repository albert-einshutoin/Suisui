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

public struct TodayDashboardSnapshot: Equatable, Sendable {
    public let header: TodayDashboardHeaderSnapshot
    public let weather: TodayWeatherSnapshot
    public let integrations: TodayIntegrationsSnapshot
    public let externalActivity: TodayExternalActivityModel
    public let workload: TodayWorkloadSnapshot

    public init(
        header: TodayDashboardHeaderSnapshot,
        weather: TodayWeatherSnapshot,
        integrations: TodayIntegrationsSnapshot,
        externalActivity: TodayExternalActivityModel = .empty,
        workload: TodayWorkloadSnapshot
    ) {
        self.header = header
        self.weather = weather
        self.integrations = integrations
        self.externalActivity = externalActivity
        self.workload = workload
    }
}

public enum TodayDashboardSnapshotBuilder {
    public static func make(
        today: TodayWorkflowSnapshot,
        schedule: ProjectBoardScheduleReadModel,
        displayName: String,
        dailyCapacityMinutes: Int,
        now: Date,
        calendar: Calendar,
        locale: Locale = .autoupdatingCurrent,
        weatherState: TodayWeatherState = .notConfigured,
        integrationsState: TodayIntegrationStates = .notConfigured
    ) -> TodayDashboardSnapshot {
        let todayScheduledTaskCount = Set(
            schedule.weeklyCockpit.days
                .filter { calendar.isDate($0.date, inSameDayAs: now) }
                .flatMap(\.blocks)
                .map(\.task.id)
        ).count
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
                taskCount: today.plan.tasks.count,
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
            workload: TodayWorkloadSnapshotBuilder.make(
                timeBlocks: today.plan.timeBlocks,
                focusTaskID: today.plan.recommendedTask?.id,
                capacityMinutes: dailyCapacityMinutes == 0 ? AppSettings.default.dailyWorkCapacityMinutes : dailyCapacityMinutes,
                plannedTaskCount: today.plan.tasks.count
            )
        )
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
