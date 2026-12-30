import Foundation

/// Deterministic workspace decisions. No view state, stores, or providers.
enum LocalPlanningPolicy {
    static func todayTasks(
        from tasks: [ProjectBoardTask],
        on referenceDate: Date,
        calendar: Calendar
    ) -> [ProjectBoardTask] {
        guard let end = calendar.dateInterval(of: .day, for: referenceDate)?.end else { return [] }
        let dates = WorkDates.gregorian(timeZone: calendar.timeZone)
        return tasks.compactMap { task -> (task: ProjectBoardTask, due: Date)? in
            guard let due = dates.due(task.dueAt), due < end else { return nil }
            return (task, due)
        }.sorted { lhs, rhs in
            lhs.due == rhs.due ? lhs.task.id > rhs.task.id : lhs.due < rhs.due
        }.map(\.task)
    }

    static func missedTaskItems(
        projects: [ProjectBoardProject],
        dayInterval: DateInterval,
        staleCutoff: Date,
        reviewState: (Int64) -> (lastReviewedAt: Date?, isNewlyMissed: Bool)
    ) -> [MissedTaskReviewItem] {
        let dates = WorkDates.gregorian()
        var candidates: [(item: MissedTaskReviewItem, due: Date)] = []
        for project in projects {
            for task in project.tasks where task.status != .done {
                let due = dates.due(task.dueAt)
                let reasons = missedTaskReasons(
                    for: task, due: due, updated: dates.recorded(task.updatedAt),
                    dayInterval: dayInterval, staleCutoff: staleCutoff
                )
                guard !reasons.isEmpty else { continue }
                let state = reviewState(task.id)
                let item = MissedTaskReviewItem(
                    task: task, projectTitle: project.title, reasons: reasons,
                    lastReviewedAt: state.lastReviewedAt, isNewlyMissed: state.isNewlyMissed
                )
                candidates.append((item, due ?? .distantFuture))
            }
        }
        return candidates.sorted { lhs, rhs in
            let left = (missedTaskQueueRank(lhs.item), lhs.item.task.priority.sortRank, lhs.due)
            let right = (missedTaskQueueRank(rhs.item), rhs.item.task.priority.sortRank, rhs.due)
            return left == right ? lhs.item.task.id > rhs.item.task.id : left < right
        }.map(\.item)
    }

    private static func missedTaskReasons(
        for task: ProjectBoardTask,
        due taskDueDate: Date?,
        updated: Date?,
        dayInterval: DateInterval,
        staleCutoff: Date
    ) -> [MissedTaskReviewReason] {
        var reasons: [MissedTaskReviewReason] = []
        if taskDueDate.map({ $0 < dayInterval.start }) == true {
            reasons.append(.overdue)
        } else if let taskDueDate, taskDueDate >= dayInterval.start && taskDueDate < dayInterval.end {
            reasons.append(.dueToday)
        }
        if task.status == .blocked {
            reasons.append(.blocked)
        }
        if task.dueAt == nil {
            reasons.append(.unscheduled)
        }
        if updated.map({ $0 < staleCutoff }) == true {
            reasons.append(.stale)
        }
        return reasons
    }

    static func isImmediateMissedTask(_ item: MissedTaskReviewItem) -> Bool {
        item.reasons.contains(.overdue)
            || item.reasons.contains(.blocked)
            || item.reasons.contains(.unscheduled)
            || item.reasons.contains(.stale)
    }

    private static func missedTaskQueueRank(_ item: MissedTaskReviewItem) -> Int {
        if item.reasons.contains(.overdue) {
            return 0
        }
        if item.reasons.contains(.blocked) {
            return 1
        }
        if item.reasons.contains(.stale) {
            return 2
        }
        if item.reasons.contains(.unscheduled) {
            return 3
        }
        return 4
    }

    static func isInboxProject(_ project: ProjectBoardProject) -> Bool {
        project.title.caseInsensitiveCompare("Inbox") == .orderedSame
    }

    static func todayPlan(
        from tasks: [ProjectBoardTask],
        on referenceDate: Date,
        calendar: Calendar
    ) -> TodayWorkflowPlan {
        let dates = WorkDates.gregorian(timeZone: calendar.timeZone)
        let interval = calendar.dateInterval(of: .day, for: referenceDate)
        let dayStart = interval?.start ?? referenceDate
        var overdue: [ProjectBoardTask] = []
        var dueTodayCount = 0
        for task in tasks {
            guard let due = dates.due(task.dueAt) else { continue }
            if due < dayStart {
                overdue.append(task)
            } else if let interval, due < interval.end {
                dueTodayCount += 1
            }
        }
        let recommended = overdue.first { $0.priority == .high } ?? overdue.first
            ?? tasks.first { $0.priority == .high } ?? tasks.first
        let ordered = orderedTimeBlockTasks(tasks, recommendedTask: recommended)
        return TodayWorkflowPlan(
            tasks: tasks,
            overdueCount: overdue.count,
            dueTodayCount: dueTodayCount,
            recommendedTask: recommended,
            recommendationReason: recommendationReason(for: recommended, isOverdue: !overdue.isEmpty),
            timeBlocks: timeBlocks(for: ordered, startingAt: referenceDate, calendar: calendar)
        )
    }

    private static func recommendationReason(for task: ProjectBoardTask?, isOverdue: Bool) -> String {
        guard let task else {
            return "No due work is scheduled for today."
        }
        if isOverdue && task.priority == .high {
            return "Overdue high-priority work should be cleared first."
        }
        if isOverdue {
            return "Overdue work should be cleared before new tasks."
        }
        if task.priority == .high {
            return "High-priority work is the best first task."
        }
        return "Earliest due task keeps today on track."
    }

    static func prioritizedTodayTimeBlocks(
        plan: TodayWorkflowPlan,
        taskID: Int64?,
        referenceDate: Date,
        calendar: Calendar
    ) -> [TodayTimeBlock] {
        guard let taskID,
              let task = plan.tasks.first(where: { $0.id == taskID }) else {
            return plan.timeBlocks
        }

        // The rail action is an explicit user choice, so the draft must include
        // that task even when the normal recommendation order would place it later.
        return timeBlocks(
            for: orderedTimeBlockTasks(plan.tasks, recommendedTask: task),
            startingAt: referenceDate,
            calendar: calendar
        )
    }

    static func orderedTimeBlockTasks(
        _ tasks: [ProjectBoardTask],
        recommendedTask: ProjectBoardTask?
    ) -> [ProjectBoardTask] {
        guard let recommendedTask else {
            return tasks
        }

        return [recommendedTask] + tasks.filter { $0.id != recommendedTask.id }
    }

    static func timeBlocks(
        for tasks: [ProjectBoardTask],
        startingAt referenceDate: Date,
        calendar: Calendar
    ) -> [TodayTimeBlock] {
        let firstBlockStart = roundedTimeBlockStart(from: referenceDate, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = calendar.timeZone

        return tasks.prefix(4).enumerated().compactMap { offset, task in
            guard let start = calendar.date(byAdding: .minute, value: offset * 30, to: firstBlockStart),
                  let end = calendar.date(byAdding: .minute, value: 30, to: start) else {
                return nil
            }
            return TodayTimeBlock(
                label: "\(formatter.string(from: start))-\(formatter.string(from: end))",
                task: task,
                startAt: isoFormatter.string(from: start),
                endAt: isoFormatter.string(from: end)
            )
        }
    }

    static func scheduleDraftTimeBlock(
        for task: ProjectBoardTask,
        existingBlocks: [TodayTimeBlock],
        referenceDate: Date,
        calendar: Calendar
    ) -> TodayTimeBlock? {
        let isoFormatter = ISO8601DateFormatter()
        let nextStart = existingBlocks.last?.endAt.flatMap { isoFormatter.date(from: $0) }
            ?? calendar.date(
                byAdding: .minute,
                value: existingBlocks.count * 30,
                to: roundedTimeBlockStart(from: referenceDate, calendar: calendar)
            )
            ?? referenceDate
        return timeBlocks(
            for: [task],
            startingAt: nextStart,
            calendar: calendar
        ).first
    }

    private static func roundedTimeBlockStart(from referenceDate: Date, calendar: Calendar) -> Date {
        DailyPlanningReviewRefreshSchedule.roundedTimeBlockStart(
            from: referenceDate,
            calendar: calendar
        )
    }
}

extension ProjectTaskPriority {
    var sortRank: Int {
        switch self {
        case .high:
            0
        case .medium:
            1
        case .low:
            2
        }
    }
}
