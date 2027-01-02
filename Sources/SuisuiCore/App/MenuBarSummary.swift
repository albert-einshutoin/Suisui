import Combine
import Foundation

public struct MenuBarRecentProject: Equatable, Sendable, Identifiable {
    public let id: Int64
    public let title: String

    public init(id: Int64, title: String) {
        self.id = id
        self.title = title
    }
}

public struct MenuBarSummary: Equatable, Sendable {
    public var todayTaskCount: Int
    public var overdueTaskCount: Int
    public var dueThisWeekCount: Int
    public var recentProjects: [MenuBarRecentProject]

    public init(
        todayTaskCount: Int = 0,
        overdueTaskCount: Int = 0,
        dueThisWeekCount: Int = 0,
        recentProjects: [MenuBarRecentProject] = []
    ) {
        self.todayTaskCount = todayTaskCount
        self.overdueTaskCount = overdueTaskCount
        self.dueThisWeekCount = dueThisWeekCount
        self.recentProjects = recentProjects
    }

    public init(deadlineSummary: DeadlineSummary, recentProjects: [MenuBarRecentProject] = []) {
        self.init(
            todayTaskCount: deadlineSummary.today.count,
            overdueTaskCount: deadlineSummary.overdue.count,
            dueThisWeekCount: deadlineSummary.thisWeek.count,
            recentProjects: recentProjects
        )
    }

    public static let empty = MenuBarSummary()
}

public enum MenuBarSummaryTone: Equatable, Sendable {
    case normal
    case attention
}

public struct MenuBarSummaryRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var value: String
    public var systemImage: String
    public var tone: MenuBarSummaryTone

    public init(id: String, title: String, value: String, systemImage: String, tone: MenuBarSummaryTone = .normal) {
        self.id = id
        self.title = title
        self.value = value
        self.systemImage = systemImage
        self.tone = tone
    }
}

public struct MenuBarSummaryViewModel: Equatable, Sendable {
    public var summary: MenuBarSummary

    public init(summary: MenuBarSummary = .empty) {
        self.summary = summary
    }

    public var todayLabel: String {
        summary.todayTaskCount == 1 ? "1 task today" : "\(summary.todayTaskCount) tasks today"
    }

    public var overdueLabel: String {
        summary.overdueTaskCount == 1 ? "1 overdue" : "\(summary.overdueTaskCount) overdue"
    }

    public var thisWeekLabel: String {
        summary.dueThisWeekCount == 1 ? "1 due this week" : "\(summary.dueThisWeekCount) due this week"
    }

    public var hasRecentProjects: Bool {
        !summary.recentProjects.isEmpty
    }

    public var rows: [MenuBarSummaryRow] {
        [
            MenuBarSummaryRow(id: "today", title: "Today", value: todayLabel, systemImage: "calendar"),
            MenuBarSummaryRow(
                id: "overdue",
                title: "Overdue",
                value: overdueLabel,
                systemImage: "exclamationmark.triangle",
                tone: summary.overdueTaskCount > 0 ? .attention : .normal
            ),
            MenuBarSummaryRow(id: "this-week", title: "This Week", value: thisWeekLabel, systemImage: "clock")
        ]
    }

    public var emptyStateLabel: String? {
        guard summary.todayTaskCount == 0,
              summary.overdueTaskCount == 0,
              summary.dueThisWeekCount == 0,
              summary.recentProjects.isEmpty else {
            return nil
        }

        return "No deadlines need attention"
    }
}

public protocol MenuBarSummaryProviding: Sendable {
    func loadMenuBarSummary() throws -> MenuBarSummary
}

public final class SQLiteMenuBarSummaryProvider: MenuBarSummaryProviding, @unchecked Sendable {
    private let connection: SQLiteConnection
    private let projectStore: SQLiteProjectStore
    private let taskStore: SQLiteTaskStore

    public init(connection: SQLiteConnection) {
        self.connection = connection
        self.projectStore = SQLiteProjectStore(connection: connection)
        self.taskStore = SQLiteTaskStore(connection: connection)
    }

    public convenience init(path: String, migrations: [DatabaseMigration] = CoreMigrations.current) throws {
        let connection = try SQLiteConnection(path: path)
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: migrations)
        self.init(connection: connection)
    }

    public func loadMenuBarSummary() throws -> MenuBarSummary {
        let deadlineSummary = try DeadlineQueryService(projectStore: projectStore, taskStore: taskStore).summary()
        let recentProjects = try projectStore.list().prefix(3).map { MenuBarRecentProject(id: $0.id, title: $0.title) }
        return MenuBarSummary(
            deadlineSummary: deadlineSummary,
            recentProjects: Array(recentProjects)
        )
    }
}

@MainActor
public final class MenuBarSummaryController: ObservableObject {
    @Published public private(set) var viewModel: MenuBarSummaryViewModel
    @Published public private(set) var errorMessage: String?

    private var provider: (any MenuBarSummaryProviding)?
    private let providerFactory: () throws -> any MenuBarSummaryProviding

    public init(
        provider: any MenuBarSummaryProviding,
        initialViewModel: MenuBarSummaryViewModel = MenuBarSummaryViewModel()
    ) {
        self.provider = provider
        self.providerFactory = { provider }
        self.viewModel = initialViewModel
    }

    public init(
        providerFactory: @escaping () throws -> any MenuBarSummaryProviding,
        initialViewModel: MenuBarSummaryViewModel = MenuBarSummaryViewModel()
    ) {
        self.provider = nil
        self.providerFactory = providerFactory
        self.viewModel = initialViewModel
    }

    public var emptyStateLabel: String? {
        guard errorMessage == nil else {
            return nil
        }
        return viewModel.emptyStateLabel
    }

    public func refresh() {
        do {
            let provider = try resolvedProvider()
            viewModel = MenuBarSummaryViewModel(summary: try provider.loadMenuBarSummary())
            errorMessage = nil
        } catch {
            errorMessage = "Menu bar summary is unavailable."
        }
    }

    private func resolvedProvider() throws -> any MenuBarSummaryProviding {
        if let provider {
            return provider
        }
        // The menu bar extra exists before the main window. Delaying SQLite
        // opening until refresh keeps app launch and visible-window recovery
        // from blocking on menu-only summary data.
        let provider = try providerFactory()
        self.provider = provider
        return provider
    }
}
