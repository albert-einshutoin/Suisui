import Foundation

/// A read-only ordering of a project's tasks by who has to look next. It is
/// derived from the stored status and due date and never writes either, so the
/// board stays the place where status changes.
public struct ProjectBoardFlowSection: Equatable, Identifiable, Sendable {
    /// Declaration order is display order.
    public enum Kind: String, CaseIterable, Sendable {
        case attention, inProgress, next, later, done
    }

    public enum AttentionReason: String, Sendable {
        case blocked, overdue
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public let task: ProjectBoardTask
        public let reasons: [AttentionReason]
        public var id: Int64 { task.id }
    }

    public let kind: Kind
    public let items: [Item]
    public var id: Kind { kind }

    /// Every section is returned even when empty, so a count can always be shown.
    public static func sections(
        for tasks: [ProjectBoardTask],
        on referenceDate: Date,
        calendar: Calendar = .current
    ) -> [ProjectBoardFlowSection] {
        var grouped: [Kind: [Item]] = [:]
        for task in tasks {
            var reasons: [AttentionReason] = []
            if task.status == .blocked { reasons.append(.blocked) }
            if task.isOverdueForToday(on: referenceDate, calendar: calendar) { reasons.append(.overdue) }
            let kind: Kind = switch task.status {
            case _ where !reasons.isEmpty: .attention
            case .blocked: .attention
            case .inProgress: .inProgress
            case .planned: .next
            case .backlog: .later
            case .done: .done
            }
            grouped[kind, default: []].append(Item(task: task, reasons: reasons))
        }
        return Kind.allCases.map { kind in
            ProjectBoardFlowSection(kind: kind, items: sorted(grouped[kind] ?? [], calendar: calendar))
        }
    }

    /// Sooner deadline, then higher priority, then the board's own order.
    private static func sorted(_ items: [Item], calendar: Calendar) -> [Item] {
        items.enumerated().map { offset, item in
            let due = item.task.dueAt.flatMap { SuisuiTimestampDisplay.parse($0, calendar: calendar)?.date }
            let priority = ProjectTaskPriority.allCases.firstIndex(of: item.task.priority) ?? 0
            return (item: item, key: (due ?? .distantFuture, -priority, offset))
        }
        .sorted { $0.key < $1.key }
        .map(\.item)
    }
}
