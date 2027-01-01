import Foundation

/// The three places of the app. A person only ever has to know these: what is
/// happening now, when things happen, and what the work belongs to.
public enum ProjectBoardPlace: String, CaseIterable, Hashable, Identifiable, Sendable {
    case today
    case schedule
    case projects

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Today"
        case .schedule: "Schedule"
        case .projects: "Projects"
        }
    }

    public var systemImage: String {
        switch self {
        case .today: "sun.max"
        case .schedule: "calendar"
        case .projects: "square.grid.2x2"
        }
    }

    public var route: BoardRoute {
        switch self {
        case .today: .primary(.today)
        case .schedule: .review(.schedule)
        case .projects: .primary(.projects)
        }
    }

    /// The place a screen belongs to. Settings belongs to none of them.
    public static func containing(_ route: BoardRoute) -> ProjectBoardPlace? {
        switch route {
        case .review(.schedule): .schedule
        case .primary(.projects), .project, .smartList: .projects
        case .primary, .review, .voiceCommand: .today
        case .settings: nil
        }
    }
}

/// Full lists behind the cards on Today. Nobody has to visit them: each one
/// answers "show me all of it" and leads back to where it was opened.
public enum ProjectBoardDeepScreen: String, CaseIterable, Hashable, Identifiable, Sendable {
    case inbox
    case pendingActions
    case completed
    case automationActivity

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: "Inbox"
        case .pendingActions: "Pending Actions"
        case .completed: "Completed"
        case .automationActivity: "Automation Activity"
        }
    }

    public var systemImage: String {
        switch self {
        case .inbox: "tray"
        case .pendingActions: "checkmark.shield"
        case .completed: "checkmark.circle"
        case .automationActivity: "clock.arrow.circlepath"
        }
    }

    public var route: BoardRoute {
        switch self {
        case .inbox: .primary(.inbox)
        case .pendingActions: .review(.assistantQueue)
        case .completed: .review(.completed)
        case .automationActivity: .review(.automationActivity)
        }
    }
}

/// Where the back button leads. A place has no back button; any other screen
/// leads to the screen it was opened from, or to its own place when a saved
/// window or a link opened it directly.
public struct ProjectBoardTrail: Equatable, Sendable {
    private var visited: [BoardRoute] = []

    public init() {}

    public static func isPlace(_ route: BoardRoute) -> Bool {
        ProjectBoardPlace.allCases.contains { $0.route == route }
    }

    public func destination(from route: BoardRoute) -> BoardRoute? {
        guard !Self.isPlace(route) else { return nil }
        if let previous = visited.last { return previous }
        return (ProjectBoardPlace.containing(route) ?? .today).route
    }

    /// Call when the shown screen changes, whoever changed it.
    public mutating func move(from previous: BoardRoute, to next: BoardRoute) {
        guard previous != next else { return }
        if Self.isPlace(next) {
            visited.removeAll()
        } else if let index = visited.lastIndex(of: next) {
            // Going back, or opening a screen already on the way here: drop the
            // loop so Back never bounces between the same two screens.
            visited.removeSubrange(index...)
        } else {
            visited.append(previous)
        }
    }
}
