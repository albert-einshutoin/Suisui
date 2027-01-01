import Foundation

/// Today's clock-bound commitments in the order they happen, with the current
/// moment and the free stretches between them.
public struct TodayDayFlow: Equatable, Sendable {
    public enum Row: Identifiable, Equatable, Sendable {
        case task(WeeklyScheduleBlock)
        case event(ExternalScheduleEvent)
        case free(from: Date, to: Date)
        case now(Date)

        public var id: String {
            switch self {
            case .task(let block): "task-\(block.id)"
            case .event(let event): "event-\(event.id)"
            case .free(let from, _): "free-\(Int(from.timeIntervalSince1970))"
            case .now: "now"
            }
        }
    }

    /// A gap shorter than this is a breather, not time worth offering.
    public static let minimumFreeSeconds: TimeInterval = 30 * 60

    public let allDayEvents: [ExternalScheduleEvent]
    public let rows: [Row]

    /// Tasks that already have a time today, so the list below does not repeat them.
    public var taskIDs: Set<Int64> {
        Set(rows.compactMap { row in
            if case .task(let block) = row { block.task.id } else { nil }
        })
    }

    public var hasCommitments: Bool {
        !allDayEvents.isEmpty || rows.contains { row in
            switch row {
            case .task, .event: true
            case .free, .now: false
            }
        }
    }

    public init(
        blocks: [WeeklyScheduleBlock],
        events: [ExternalScheduleEvent],
        now: Date,
        calendar: Calendar
    ) {
        struct Commitment {
            let row: Row
            let start: Date
            let end: Date
            var blocksAvailability = true
        }

        let day = calendar.dateInterval(of: .day, for: now) ?? DateInterval(start: now, duration: 86_400)
        let dayKey = Self.dateKey(for: now, timeZone: calendar.timeZone)
        allDayEvents = events.filter { event in
            guard event.isAllDay else { return false }
            // Date keys are the provider's own calendar days. Comparing instants
            // instead would shift all-day events across time zones.
            if let first = event.allDayStartDateKey, let end = event.allDayEndDateKey {
                return first <= dayKey && dayKey < end
            }
            return event.startAt < day.end && event.endAt > day.start
        }

        var commitments = blocks.compactMap { block -> Commitment? in
            guard let start = block.startAt, calendar.isDate(start, inSameDayAs: now) else { return nil }
            return Commitment(row: .task(block), start: start, end: max(block.endAt ?? start, start))
        }
        commitments += events.compactMap { event in
            guard !event.isAllDay, event.startAt < day.end, event.endAt > day.start else { return nil }
            return Commitment(
                row: .event(event),
                start: event.startAt,
                end: event.endAt,
                blocksAvailability: event.blocksAvailability
            )
        }
        // Ties keep input order so refreshing the same day never shuffles rows.
        commitments = commitments.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)

        var rows: [Row] = []
        var hasPlacedNow = false
        // Time that has already passed cannot be used, so free stretches are
        // only ever measured from the current moment onward.
        var occupiedUntil = now
        for commitment in commitments {
            if !hasPlacedNow, commitment.start > now {
                rows.append(.now(now))
                hasPlacedNow = true
            }
            if commitment.start.timeIntervalSince(occupiedUntil) >= Self.minimumFreeSeconds {
                rows.append(.free(from: occupiedUntil, to: commitment.start))
            }
            rows.append(commitment.row)
            if commitment.blocksAvailability {
                occupiedUntil = max(occupiedUntil, commitment.end)
            }
        }
        if !hasPlacedNow, !commitments.isEmpty {
            rows.append(.now(now))
        }
        self.rows = rows
    }

    /// Providers send all-day events as Gregorian calendar days whatever
    /// calendar the person reads dates in.
    private static func dateKey(for date: Date, timeZone: TimeZone) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Whether a commitment is already over and can be shown quietly.
    public static func isPast(_ row: Row, at now: Date) -> Bool {
        switch row {
        case .task(let block): (block.endAt ?? block.startAt).map { $0 <= now } ?? false
        case .event(let event): event.endAt <= now
        case .free, .now: false
        }
    }
}
