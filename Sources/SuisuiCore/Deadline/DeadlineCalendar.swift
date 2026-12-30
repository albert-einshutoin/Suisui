import Foundation

extension AppSettings {
    // Resolve the same configured local day in queries, periodic checks and notifications.
    var deadlineCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return calendar
    }
}

struct DeadlineDayBounds {
    var todayStart: Date
    var tomorrowStart: Date
    var dayAfterTomorrowStart: Date
    var nextThreeDaysEnd: Date
    var thisWeekEnd: Date

    init(now: Date, calendar: Calendar) {
        todayStart = calendar.startOfDay(for: now)
        tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        dayAfterTomorrowStart = calendar.date(byAdding: .day, value: 2, to: todayStart) ?? tomorrowStart
        nextThreeDaysEnd = calendar.date(byAdding: .day, value: 3, to: todayStart) ?? dayAfterTomorrowStart
        thisWeekEnd = calendar.date(byAdding: .day, value: 7, to: todayStart) ?? nextThreeDaysEnd
    }
}
