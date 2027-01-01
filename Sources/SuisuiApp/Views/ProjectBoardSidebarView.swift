import SuisuiCore
import SwiftUI

/// Only work that waits for the user is counted; every other row stays quiet.
struct ProjectBoardSidebarCounts: Equatable {
    let inbox: Int
    let needsAttention: Int

    func count(for itemID: ProjectBoardSidebarItemID) -> Int {
        switch itemID {
        case .inbox: inbox
        case .pendingActions: needsAttention
        case .secretary, .today, .schedule, .completed, .projects, .settings: 0
        }
    }
}

/// The only navigation list. A native `List` provides arrow-key movement,
/// type-to-select and row semantics that a stack of buttons does not.
struct ProjectBoardSidebarView: View {
    @Binding var route: BoardRoute
    let counts: ProjectBoardSidebarCounts
    let projects: [ProjectBoardProject]
    let smartLists: [SmartList]
    /// Also the expansion state of the group that holds archived projects:
    /// they are loaded only while that group is open.
    let showsArchivedProjects: Bool
    let onOpenSearch: () -> Void
    let onAddTask: () -> Void
    let onCreateProject: () -> Void
    let onSetShowsArchivedProjects: (Bool) -> Void
    let onMoveDroppedTasks: ([String], Int64) -> Bool
    let onCreateSmartList: () -> Void
    let onDeleteSmartList: (SmartList) -> Void

    @AppStorage("projectBoard.sidebar.projectsExpanded") private var isProjectsExpanded = true
    // Collapsed until used, so people who never open a smart list see one line.
    @AppStorage("projectBoard.sidebar.smartListsExpanded") private var isSmartListsExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: SuisuiSpacing.sm) {
                searchButton
                addTaskButton
            }
            .padding(.horizontal, SuisuiSpacing.md)
            .padding(.vertical, SuisuiSpacing.sm)

            navigationList

            settingsButton
                .padding(.horizontal, SuisuiSpacing.sm)
                .padding(.vertical, SuisuiSpacing.sm)
        }
        // Runs only when the route changes, so a group the user collapses stays collapsed.
        .onChange(of: route, initial: true) { revealSelectedRow() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-board-sidebar")
        .accessibilityLabel(Text(LocalizedStringKey("Primary navigation")))
        .accessibilityHint(Text(LocalizedStringKey("Moves between your work, projects, and smart lists.")))
    }

    private var navigationList: some View {
        List(selection: selection) {
            Section {
                ForEach(ProjectBoardSidebarPresentation.items, id: \.id) { item in
                    destinationRow(item)
                }
            }

            Section(isExpanded: $isProjectsExpanded) {
                destinationRow(ProjectBoardSidebarPresentation.allProjects)
                projectRows(projects.filter { !$0.isCompleted && !$0.isArchived })
                DisclosureGroup(isExpanded: finishedProjectsExpansion) {
                    projectRows(projects.filter { $0.isCompleted || $0.isArchived })
                } label: {
                    Text("Completed and Archived")
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("project-board-show-archived")
                .accessibilityHint("Shows archived projects in the sidebar without deleting local data.")
            } header: {
                sectionHeader(
                    "Projects",
                    addLabel: "Add Project",
                    addHint: "Creates a new local project and selects it.",
                    addIdentifier: "project-board-add-project",
                    onAdd: onCreateProject
                )
            }

            Section(isExpanded: $isSmartListsExpanded) {
                ForEach(smartLists) { smartListRow($0) }
            } header: {
                sectionHeader(
                    "Smart Lists",
                    addLabel: "New Smart List…",
                    addHint: "Creates a saved filter for tasks.",
                    addIdentifier: "sidebar-add-smart-list",
                    onAdd: onCreateSmartList
                )
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("project-board-sidebar-list")
        .accessibilityLabel(Text(LocalizedStringKey("Primary navigation")))
    }

    private var searchButton: some View {
        Button(action: onOpenSearch) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .accessibilityHidden(true)
                Text(LocalizedStringKey("Search"))
                Spacer(minLength: 4)
                Text(verbatim: "⌘K")
                    .font(.caption)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 30)
            .suisuiLiquidGlassControlSurface(cornerRadius: SuisuiRadius.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("Search")))
        .accessibilityIdentifier("sidebar-open-search")
        .accessibilityHint(Text(LocalizedStringKey("Opens the command palette.")))
        .help(LocalizedStringKey("Opens the command palette."))
    }

    private var addTaskButton: some View {
        Button(action: onAddTask) {
            Image(systemName: "square.and.pencil")
                .frame(width: 30, height: 30)
                .suisuiLiquidGlassControlSurface(cornerRadius: SuisuiRadius.card, interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("Add Task")))
        .accessibilityIdentifier("sidebar-quick-add-task")
        .accessibilityHint(Text(LocalizedStringKey("Opens the inline composer for a new local task.")))
        .help(LocalizedStringKey("Add Task"))
    }

    private var settingsButton: some View {
        let item = ProjectBoardSidebarPresentation.settings
        let isSelected = route == item.route
        return Button {
            route = item.route
        } label: {
            Label(LocalizedStringKey(item.title), systemImage: item.systemImage)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(
                    isSelected ? SuisuiSurface.elevatedSelection : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: SuisuiRadius.control, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sidebar-action-settings")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(LocalizedStringKey("Opens this section."))
    }

    private func sectionHeader(
        _ title: LocalizedStringKey,
        addLabel: LocalizedStringKey,
        addHint: LocalizedStringKey,
        addIdentifier: String,
        onAdd: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(addLabel)
            .accessibilityLabel(addLabel)
            .accessibilityIdentifier(addIdentifier)
            .accessibilityHint(addHint)
        }
    }

    private func destinationRow(_ item: ProjectBoardSidebarItemPresentation) -> some View {
        let count = counts.count(for: item.id)
        return Label(LocalizedStringKey(item.title), systemImage: item.systemImage)
            .badge(count)
            .sidebarRow(item.route, selection: $route)
            .accessibilityLabel(Text(LocalizedStringKey(item.title)))
            .accessibilityValue(
                count > 0
                    ? localizedCount(count, one: "%d item needs attention", other: "%d items need attention")
                    : ""
            )
            .accessibilityIdentifier(accessibilityIdentifier(for: item.id))
            .accessibilityHint(Text(LocalizedStringKey("Opens this section.")))
    }

    private func projectRows(_ projects: [ProjectBoardProject]) -> some View {
        ForEach(projects) { project in
            Label {
                Text(verbatim: project.title)
                    .lineLimit(1)
                    .help(project.title)
            } icon: {
                Image(
                    systemName: project.isArchived
                        ? "archivebox"
                        : project.isCompleted ? "checkmark.circle" : "folder"
                )
            }
            .sidebarRow(.project(project.id), selection: $route)
            .accessibilityLabel(project.sidebarAccessibilityLabel)
            .accessibilityIdentifier("project-sidebar-row-\(project.id)")
            .dropDestination(for: String.self) { rawIDs, _ in
                onMoveDroppedTasks(rawIDs, project.id)
            }
        }
    }

    private func smartListRow(_ smartList: SmartList) -> some View {
        // Fixed names stay localizable; user-authored names stay verbatim.
        let title = smartList.isPreset ? localizedDisplay(smartList.name) : smartList.name
        return Label {
            Text(verbatim: title)
                .lineLimit(1)
        } icon: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
        .sidebarRow(.smartList(smartList.id), selection: $route)
        .accessibilityLabel(title)
        .accessibilityIdentifier("sidebar-smart-list-row-\(smartList.id)")
        .contextMenu {
            if !smartList.isPreset {
                Button(role: .destructive) {
                    onDeleteSmartList(smartList)
                } label: {
                    Label("Delete Smart List", systemImage: "trash")
                }
            }
        }
    }

    private var selection: Binding<BoardRoute?> {
        Binding(
            get: { ProjectBoardSidebarPresentation.selectedRoute(for: route) },
            // Clicking empty space clears a List selection; the board always shows something.
            set: { route = $0 ?? route }
        )
    }

    private var finishedProjectsExpansion: Binding<Bool> {
        Binding(get: { showsArchivedProjects }, set: onSetShowsArchivedProjects)
    }

    private func revealSelectedRow() {
        switch route {
        case .project(let id):
            isProjectsExpanded = true
            if !showsArchivedProjects, projects.contains(where: { $0.id == id && $0.isCompleted }) {
                onSetShowsArchivedProjects(true)
            }
        case .primary(.projects):
            isProjectsExpanded = true
        case .smartList:
            isSmartListsExpanded = true
        case .primary, .review, .settings, .voiceCommand:
            break
        }
    }

    private func accessibilityIdentifier(for itemID: ProjectBoardSidebarItemID) -> String {
        switch itemID {
        case .secretary: "sidebar-destination-secretary"
        case .today: "sidebar-destination-today"
        case .inbox: "sidebar-destination-inbox"
        case .schedule: "sidebar-destination-schedule"
        case .pendingActions: "sidebar-destination-pending-actions"
        case .completed: "sidebar-destination-completed"
        case .projects: "sidebar-destination-projects"
        case .settings: "sidebar-action-settings"
        }
    }
}

private extension View {
    /// A List row is static text to assistive technology. Making it a button
    /// with a default action lets VoiceOver, Voice Control and UI scripts open
    /// it directly instead of moving the table selection.
    func sidebarRow(_ destination: BoardRoute, selection route: Binding<BoardRoute>) -> some View {
        tag(destination)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(
                ProjectBoardSidebarPresentation.selectedRoute(for: route.wrappedValue) == destination ? .isSelected : []
            )
            .accessibilityAction { route.wrappedValue = destination }
    }
}

private extension ProjectBoardProject {
    var sidebarAccessibilityLabel: String {
        let state = localizedDisplay(isArchived ? "Archived" : isCompleted ? "Completed" : "Active")
        return "\(title), \(state), \(localizedTaskCount(taskCount))"
    }
}
