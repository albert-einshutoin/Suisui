import Foundation

struct TaskReviewCandidate: Sendable {
    enum Timing: Sendable {
        case overdue(Date)
        case today
        case upcoming(Date)
        case undated

        var bucket: Int {
            switch self {
            case .overdue: 0
            case .today: 1
            // Undated high-priority work competes with future work on priority.
            case .upcoming, .undated: 2
            }
        }
    }

    let task: ProjectBoardTask
    let timing: Timing
    private let sortKey: (Int, Int, Int, Int64)

    var isUrgent: Bool {
        switch timing {
        case .overdue, .today: true
        case .upcoming, .undated: false
        }
    }

    static func ranked(
        from tasks: [ProjectBoardTask],
        referenceDate: Date,
        calendar: Calendar,
        lookaheadHours: Int
    ) -> [Self] {
        let day = calendar.dateInterval(of: .day, for: referenceDate)
        let start = day?.start ?? referenceDate
        let end = day?.end ?? referenceDate
        let horizon = referenceDate.addingTimeInterval(TimeInterval(lookaheadHours) * 3_600)

        // Formatters belong to this batch so different calendars never share mutable state.
        lazy var fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()
        lazy var internet = ISO8601DateFormatter()
        lazy var dateOnly: DateFormatter = {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()

        return tasks.compactMap { task -> Self? in
            guard task.status != .done, task.status != .blocked else { return nil }
            let timing: Timing
            let timestamp: Int
            if let raw = task.dueAt {
                guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let due = fractional.date(from: raw) ?? internet.date(from: raw) ?? dateOnly.date(from: raw),
                      due <= horizon else { return nil }
                if due < start {
                    timing = .overdue(due)
                } else if due < end {
                    timing = .today
                } else {
                    timing = .upcoming(due)
                }
                timestamp = Int(due.timeIntervalSince1970)
            } else {
                guard task.priority == .high else { return nil }
                timing = .undated
                timestamp = .max
            }

            // Preserve whole-second ties: older local work gets the limited review slots first.
            return Self(task: task, timing: timing, sortKey: (timing.bucket, task.priority.sortRank, timestamp, task.id))
        }.sorted { $0.sortKey < $1.sortKey }
    }
}
