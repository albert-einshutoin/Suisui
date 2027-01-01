import Foundation

public enum ProjectBoardSidebarItemID: String, CaseIterable, Hashable, Sendable {
    case secretary
    case today
    case inbox
    case schedule
    case pendingActions
    case completed
    case projects
    case settings
}

public struct ProjectBoardSidebarItemPresentation: Equatable, Sendable {
    public let id: ProjectBoardSidebarItemID
    public let title: String
    public let systemImage: String
    public let route: BoardRoute

    public init(
        id: ProjectBoardSidebarItemID,
        title: String,
        systemImage: String,
        route: BoardRoute
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.route = route
    }
}

/// The app has one navigation list. Every route is reachable from it in one
/// step, and the numbered shortcuts follow its order.
public enum ProjectBoardSidebarPresentation {
    /// Ordered as the product flow: capture, move, review, evidence.
    public static let items: [ProjectBoardSidebarItemPresentation] = [
        .init(id: .secretary, title: "Secretary", systemImage: "person.crop.circle", route: .voiceCommand),
        .init(id: .today, title: "Today", systemImage: "sun.max", route: .primary(.today)),
        .init(id: .inbox, title: "Inbox", systemImage: "tray", route: .primary(.inbox)),
        .init(id: .schedule, title: "Schedule", systemImage: "calendar", route: .review(.schedule)),
        .init(id: .pendingActions, title: "Pending Actions", systemImage: "checkmark.shield", route: .review(.assistantQueue)),
        .init(id: .completed, title: "Completed", systemImage: "checkmark.circle", route: .review(.completed)),
    ]

    /// Leads the Projects section, above the individual projects.
    public static let allProjects = ProjectBoardSidebarItemPresentation(
        id: .projects, title: "All Projects", systemImage: "square.grid.2x2", route: .primary(.projects)
    )

    /// Settings is a utility surface, not a work destination.
    public static let settings = ProjectBoardSidebarItemPresentation(
        id: .settings, title: "Settings", systemImage: "gearshape", route: .settings
    )

    /// ⌘1, ⌘2, … in the order the sidebar shows them.
    public static let shortcutItems = items + [allProjects]

    /// The row that stays selected for a route. Saved routes without a row of
    /// their own select the row they are opened from.
    public static func selectedRoute(for route: BoardRoute) -> BoardRoute? {
        switch route {
        case .primary(.review), .review(.automationActivity): .review(.assistantQueue)
        case .settings: nil
        case .primary, .project, .smartList, .review, .voiceCommand: route
        }
    }
}
