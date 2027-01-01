import Foundation

public protocol DateProvider: Sendable {
    var now: Date { get }
}

public struct SystemDateProvider: DateProvider {
    public init() {}

    public var now: Date {
        Date()
    }
}

public enum DeadlineItemKind: String, Equatable, Sendable {
    case project
    case task

    fileprivate var sortOrder: Int {
        switch self {
        case .project:
            0
        case .task:
            1
        }
    }
}

public struct DeadlineItem: Equatable, Sendable {
    public var id: Int64
    public var kind: DeadlineItemKind
    public var title: String
    public var dueAt: Date
    public var priority: String?

    public init(id: Int64, kind: DeadlineItemKind, title: String, dueAt: Date, priority: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.dueAt = dueAt
        self.priority = priority
    }
}

public struct DeadlineSummary: Equatable, Sendable {
    public var today: [DeadlineItem]
    public var tomorrow: [DeadlineItem]
    public var nextThreeDays: [DeadlineItem]
    public var thisWeek: [DeadlineItem]
    public var overdue: [DeadlineItem]

    public init(
        today: [DeadlineItem] = [],
        tomorrow: [DeadlineItem] = [],
        nextThreeDays: [DeadlineItem] = [],
        thisWeek: [DeadlineItem] = [],
        overdue: [DeadlineItem] = []
    ) {
        self.today = today
        self.tomorrow = tomorrow
        self.nextThreeDays = nextThreeDays
        self.thisWeek = thisWeek
        self.overdue = overdue
    }
}

public final class DeadlineQueryService: @unchecked Sendable {
    private let projectStore: SQLiteProjectStore
    private let taskStore: SQLiteTaskStore
    private let dateProvider: any DateProvider
    private let settings: AppSettings

    public init(
        projectStore: SQLiteProjectStore,
        taskStore: SQLiteTaskStore,
        dateProvider: any DateProvider = SystemDateProvider(),
        settings: AppSettings = .default
    ) {
        self.projectStore = projectStore
        self.taskStore = taskStore
        self.dateProvider = dateProvider
        self.settings = settings
    }

    public func summary() throws -> DeadlineSummary {
        let items = try deadlineItems()
        let bounds = DeadlineDayBounds(now: dateProvider.now, calendar: settings.deadlineCalendar)

        return DeadlineSummary(
            today: items.inRange(bounds.todayStart, bounds.tomorrowStart),
            tomorrow: items.inRange(bounds.tomorrowStart, bounds.dayAfterTomorrowStart),
            nextThreeDays: items.inRange(bounds.todayStart, bounds.nextThreeDaysEnd),
            thisWeek: items.inRange(bounds.todayStart, bounds.thisWeekEnd),
            overdue: items.before(bounds.todayStart)
        )
    }

    private func deadlineItems() throws -> [DeadlineItem] {
        let projects = try projectStore.listDeadlineCandidates().map { record -> DeadlineItem in
            guard let deadline = record.deadline else {
                throw LocalStoreDecodingError.missingRequiredColumn(column: "projects.deadline")
            }
            guard let dueAt = DeadlineDateParser.date(
                from: deadline,
                timeZoneIdentifier: settings.timeZoneIdentifier
            ) else {
                throw LocalStoreDecodingError.invalidDate(column: "projects.deadline", value: deadline)
            }

            return DeadlineItem(
                id: record.id,
                kind: .project,
                title: record.title,
                dueAt: dueAt,
                priority: record.priority
            )
        }

        let tasks = try taskStore.listDeadlineCandidates().map { record -> DeadlineItem in
            guard let dueAtString = record.dueAt else {
                throw LocalStoreDecodingError.missingRequiredColumn(column: "tasks.due_at")
            }
            guard let dueAt = DeadlineDateParser.date(
                from: dueAtString,
                timeZoneIdentifier: settings.timeZoneIdentifier
            ) else {
                throw LocalStoreDecodingError.invalidDate(column: "tasks.due_at", value: dueAtString)
            }

            return DeadlineItem(
                id: record.id,
                kind: .task,
                title: record.title,
                dueAt: dueAt,
                priority: record.priority
            )
        }

        return (projects + tasks).deadlineSorted()
    }
}

enum DeadlineDateParser {
    static func date(from value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    static func date(from value: String, timeZoneIdentifier: String) -> Date? {
        if let date = date(from: value) {
            return date
        }

        let dateOnly = DateFormatter()
        dateOnly.calendar = Calendar(identifier: .gregorian)
        dateOnly.locale = Locale(identifier: "en_US_POSIX")
        dateOnly.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        dateOnly.dateFormat = "yyyy-MM-dd"
        dateOnly.isLenient = false
        return dateOnly.date(from: value)
    }

    static func string(from date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}

private extension Array where Element == DeadlineItem {
    func inRange(_ lowerBound: Date, _ upperBound: Date) -> [DeadlineItem] {
        filter { $0.dueAt >= lowerBound && $0.dueAt < upperBound }.deadlineSorted()
    }

    func before(_ upperBound: Date) -> [DeadlineItem] {
        filter { $0.dueAt < upperBound }.deadlineSorted()
    }

    func deadlineSorted() -> [DeadlineItem] {
        sorted { lhs, rhs in
            if lhs.dueAt != rhs.dueAt {
                return lhs.dueAt < rhs.dueAt
            }
            if lhs.kind != rhs.kind {
                return lhs.kind.sortOrder < rhs.kind.sortOrder
            }
            return lhs.id < rhs.id
        }
    }
}
