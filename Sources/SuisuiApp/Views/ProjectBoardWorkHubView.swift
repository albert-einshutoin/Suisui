import SuisuiCore
import SwiftUI

/// The single work surface for task-oriented routes and the only nested list:
/// projects expand in place instead of opening another navigation column.
/// Existing workflow views remain the owners of their mutations.
struct ProjectBoardWorkHubView<Content: View>: View {
    @Binding var route: BoardRoute
    let projects: [ProjectBoardProject]
    let smartLists: [SmartList]
    let assistantQueueCount: Int
    let showsArchivedProjects: Bool
    let onCreateProject: () -> Void
    let onToggleArchivedProjects: () -> Void
    let onMoveDroppedTasks: ([String], Int64) -> Bool
    let onCreateSmartList: () -> Void
    let onDeleteSmartList: (SmartList) -> Void
    @ViewBuilder let content: () -> Content

    // Collapsed until visited, so people who never open Projects see one row.
    @State private var isProjectsExpanded = false
    @State private var isCompletedProjectsExpanded = false
    @State private var isArchivedProjectsExpanded = true

    var body: some View {
        GeometryReader { proxy in
            switch ProjectBoardHubPresentationPolicy.presentation(for: Double(proxy.size.width)) {
            case .wide:
                HSplitView {
                    workNavigation
                        .frame(minWidth: 190, idealWidth: 220, maxWidth: 300)
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .compact:
                VStack(spacing: 0) {
                    compactNavigation
                    Divider()
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onChange(of: route, initial: true) { revealSelectedProject() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("work-hub")
        .accessibilityLabel("Work")
    }

    private var workNavigation: some View {
        List(selection: workSelection) {
            Section("Work") {
                workRow(.primary(.today), title: "Today", systemImage: "sun.max")
                workRow(.primary(.inbox), title: "Inbox", systemImage: "tray")
                workRow(.review(.completed), title: "Completed", systemImage: "checkmark.circle")
            }
            .accessibilityIdentifier("work-hub-work")

            // Above Projects, so a long project list never pushes approvals out of view.
            Section("Review") {
                workRow(
                    .review(.assistantQueue),
                    title: "Pending Actions",
                    systemImage: "tray.full",
                    count: assistantQueueCount
                )
                workRow(.review(.automationActivity), title: "Automation Activity", systemImage: "doc.text.magnifyingglass")
            }
            .accessibilityIdentifier("work-hub-review")

            Section {
                DisclosureGroup(isExpanded: $isProjectsExpanded) {
                    projectRows(activeProjects)
                    addProjectButton
                        .buttonStyle(.borderless)
                    showArchivedButton
                } label: {
                    workRow(.primary(.projects), title: "Projects", systemImage: "folder")
                }
            }
            .accessibilityIdentifier("work-hub-projects")

            if isProjectsExpanded, !completedProjects.isEmpty {
                Section("Completed Projects", isExpanded: $isCompletedProjectsExpanded) {
                    projectRows(completedProjects)
                }
                .accessibilityIdentifier("work-hub-projects-completed")
            }

            if isProjectsExpanded, showsArchivedProjects {
                Section("Archived Projects", isExpanded: $isArchivedProjectsExpanded) {
                    projectRows(archivedProjects)
                }
                .accessibilityIdentifier("work-hub-projects-archived")
            }

            Section("Smart Lists") {
                ForEach(smartLists) { smartList in
                    smartListRow(smartList)
                }

                Button(action: onCreateSmartList) {
                    Label("New Smart List…", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("work-hub-smart-list-new")
            }
            .accessibilityIdentifier("work-hub-smart-lists")
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("work-hub-navigation")
        .accessibilityLabel("Work navigation")
    }

    private var compactNavigation: some View {
        HStack(spacing: 10) {
            Menu {
                Section("Work") {
                    compactDestination(.primary(.today), title: "Today")
                    compactDestination(.primary(.inbox), title: "Inbox")
                    compactDestination(.review(.completed), title: "Completed")
                }
                Section("Review") {
                    compactDestination(.review(.assistantQueue), title: "Pending Actions")
                        .badge(assistantQueueCount)
                    compactDestination(.review(.automationActivity), title: "Automation Activity")
                }
                Section("Projects") {
                    compactDestination(.primary(.projects), title: "Projects")
                    compactProjects(activeProjects)
                }
                if !completedProjects.isEmpty {
                    Section("Completed Projects") {
                        compactProjects(completedProjects)
                    }
                }
                if showsArchivedProjects, !archivedProjects.isEmpty {
                    Section("Archived Projects") {
                        compactProjects(archivedProjects)
                    }
                }
                Section("Smart Lists") {
                    ForEach(smartLists) { smartList in
                        Button {
                            route = .smartList(smartList.id)
                        } label: {
                            Text(smartList.isPreset ? localizedDisplay(smartList.name) : smartList.name)
                        }
                    }
                    Button(action: onCreateSmartList) {
                        Label("New Smart List…", systemImage: "plus.circle")
                    }
                }
                Divider()
                Button(action: onToggleArchivedProjects) {
                    Text(showsArchivedProjects ? "Hide Archived" : "Show Archived")
                }
                .accessibilityIdentifier("work-hub-compact-toggle-archived")
                if let selectedCustomSmartList {
                    Button(role: .destructive) {
                        onDeleteSmartList(selectedCustomSmartList)
                    } label: {
                        Label("Delete Selected Smart List", systemImage: "trash")
                    }
                    .accessibilityIdentifier("work-hub-compact-delete-smart-list")
                    .accessibilityHint("Deletes only the currently selected custom smart list.")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: compactSymbol)
                        .accessibilityHidden(true)
                    // Fixed names stay localizable; user-authored names stay verbatim.
                    switch ProjectBoardCompactNavigationPresentation.work(
                        route: route,
                        projects: projects,
                        smartLists: smartLists
                    ).label {
                    case .localized(let key):
                        Text(LocalizedStringKey(key))
                    case .verbatim(let value):
                        Text(verbatim: value)
                    }
                    if selectedWorkRoute == .review(.assistantQueue), assistantQueueCount > 0 {
                        Text(verbatim: "\(assistantQueueCount)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .accessibilityLabel(
                                localizedCount(
                                    assistantQueueCount,
                                    one: "%d item needs attention",
                                    other: "%d items need attention"
                                )
                            )
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .help("Choose Work destination.")
            .accessibilityIdentifier("work-hub-compact-navigation")

            Spacer()

            if isProjectRoute {
                addProjectButton
            }
        }
        .padding(10)
    }

    private func workRow(
        _ destination: BoardRoute,
        title: LocalizedStringKey,
        systemImage: String,
        count: Int = 0
    ) -> some View {
        Label {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                if count > 0 {
                    Text(verbatim: "\(count)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .tag(destination)
        .accessibilityIdentifier(workAccessibilityIdentifier(for: destination))
    }

    private func projectRows(_ projects: [ProjectBoardProject]) -> some View {
        ForEach(projects) { project in
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .lineLimit(1)
                        .help(project.title)
                    Text(project.isArchived ? "Archived" : localizedTaskCount(project.taskCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } icon: {
                Image(
                    systemName: project.isArchived
                        ? "archivebox"
                        : project.isCompleted ? "checkmark.circle" : "folder"
                )
            }
            .tag(BoardRoute.project(project.id))
            .accessibilityIdentifier("project-sidebar-row-\(project.id)")
            .accessibilityLabel(project.accessibilityProjectsHubLabel)
            .dropDestination(for: String.self) { rawIDs, _ in
                onMoveDroppedTasks(rawIDs, project.id)
            }
        }
    }

    private var addProjectButton: some View {
        Button(action: onCreateProject) {
            Label("Add Project", systemImage: "folder.badge.plus")
        }
        .help("Add a project")
        .accessibilityIdentifier("project-board-add-project")
        .accessibilityLabel("Add Project")
        .accessibilityHint("Creates a new local project and selects it.")
    }

    private var showArchivedButton: some View {
        Button(action: onToggleArchivedProjects) {
            Label(
                "Show Archived",
                systemImage: showsArchivedProjects ? "checkmark.square" : "square"
            )
        }
        .buttonStyle(.borderless)
        .help("Show archived projects")
        .accessibilityIdentifier("project-board-show-archived")
        .accessibilityLabel("Show archived projects")
        .accessibilityValue(showsArchivedProjects ? "On" : "Off")
        .accessibilityHint("Shows archived projects in the sidebar without deleting local data.")
    }

    private func smartListRow(_ smartList: SmartList) -> some View {
        let isSelected = route == .smartList(smartList.id)
        return Label {
            if smartList.isPreset {
                Text(LocalizedStringKey(smartList.name))
            } else {
                Text(verbatim: smartList.name)
            }
        } icon: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
        .tag(BoardRoute.smartList(smartList.id))
        .contextMenu {
            if !smartList.isPreset {
                Button(role: .destructive) {
                    onDeleteSmartList(smartList)
                } label: {
                    Label("Delete Smart List", systemImage: "trash")
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("work-hub-smart-list-row-\(smartList.id)")
    }

    private func compactDestination(
        _ destination: BoardRoute,
        title: LocalizedStringKey
    ) -> some View {
        Button(title) {
            route = destination
        }
        .accessibilityIdentifier(workAccessibilityIdentifier(for: destination))
    }

    private func compactProjects(_ projects: [ProjectBoardProject]) -> some View {
        ForEach(projects) { project in
            Button {
                route = .project(project.id)
            } label: {
                Text(verbatim: project.title)
            }
        }
    }

    private var activeProjects: [ProjectBoardProject] {
        projects.filter { !$0.isCompleted && !$0.isArchived }
    }

    private var completedProjects: [ProjectBoardProject] {
        projects.filter { $0.isCompleted && !$0.isArchived }
    }

    private var archivedProjects: [ProjectBoardProject] {
        projects.filter(\.isArchived)
    }

    private var isProjectRoute: Bool {
        switch route {
        case .primary(.projects), .project: true
        case .primary, .smartList, .review, .settings, .voiceCommand: false
        }
    }

    /// Runs only when the route changes, so a list the user collapses stays collapsed.
    private func revealSelectedProject() {
        guard isProjectRoute else { return }
        isProjectsExpanded = true
        if case .project(let id) = route, completedProjects.contains(where: { $0.id == id }) {
            isCompletedProjectsExpanded = true
        }
    }

    private var selectedCustomSmartList: SmartList? {
        guard case .smartList(let id) = route else { return nil }
        return smartLists.first(where: { $0.id == id && !$0.isPreset })
    }

    private var workSelection: Binding<BoardRoute?> {
        Binding(
            get: { selectedWorkRoute },
            set: { route = $0 ?? route }
        )
    }

    private var selectedWorkRoute: BoardRoute? {
        switch route {
        case .primary(.today), .primary(.inbox), .primary(.projects), .project, .smartList,
             .review(.completed), .review(.automationActivity):
            route
        case .review(.assistantQueue), .primary(.review):
            .review(.assistantQueue)
        case .review(.schedule), .settings, .voiceCommand:
            nil
        }
    }

    private var compactSymbol: String {
        switch route {
        case .primary(.today): "sun.max"
        case .primary(.inbox): "tray"
        case .primary(.projects), .project: "folder"
        case .smartList: "line.3.horizontal.decrease.circle"
        case .review(.completed): "checkmark.circle"
        case .review(.automationActivity): "doc.text.magnifyingglass"
        case .review(.assistantQueue), .primary(.review): "tray.full"
        case .review(.schedule), .settings, .voiceCommand: "checklist"
        }
    }

    private func workAccessibilityIdentifier(for route: BoardRoute) -> String {
        switch route {
        case .primary(.today): "work-destination-today"
        case .primary(.inbox): "work-destination-inbox"
        case .primary(.projects): "work-destination-projects"
        case .review(.completed): "work-destination-completed"
        case .review(.automationActivity): "work-destination-activity"
        case .review(.assistantQueue), .primary(.review):
            "work-destination-pending-actions"
        case .smartList: "work-destination-smart-list"
        case .project, .review(.schedule), .settings, .voiceCommand:
            "work-destination"
        }
    }
}

private extension ProjectBoardProject {
    var accessibilityProjectsHubLabel: String {
        let state = localizedDisplay(isArchived ? "Archived" : isCompleted ? "Completed" : "Active")
        return "\(title), \(state), \(localizedTaskCount(taskCount))"
    }
}
