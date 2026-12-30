import Foundation

/// Use one parser per snapshot, never shared mutable formatters across tasks.
final class WorkDates {
    private lazy var iso = ISO8601DateFormatter()
    private lazy var timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private let day: DateFormatter

    init(calendar: Calendar) {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        day = formatter
    }

    static func gregorian(timeZone: TimeZone? = nil) -> Self {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone ?? TimeZone(secondsFromGMT: 0)!
        return Self(calendar: calendar)
    }

    func due(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        return iso.date(from: raw) ?? day.date(from: raw)
    }

    // SQLite timestamps are UTC. Bare dates follow the calendar of the owning view.
    func recorded(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        if let instant = iso.date(from: raw) { return instant }
        return timestamp.date(from: raw) ?? day.date(from: raw)
    }

    func dayKey(_ date: Date) -> String {
        day.string(from: date)
    }

    // Draft identifiers use the caller's numeric calendar components.
    static func draftKey(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 1,
            components.day ?? 1
        )
    }
}
