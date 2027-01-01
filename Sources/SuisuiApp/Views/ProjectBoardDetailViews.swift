import Foundation
import SuisuiCore
import SwiftUI

/// Finished work stays out of the way until someone asks for it.
private enum ProjectPortfolioFilter: String, CaseIterable, Identifiable {
    case active
    case overdue
    case completed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active:
            "Active"
        case .overdue:
            "Overdue"
        case .completed:
            "Completed and Archived"
        }
    }
}

private enum ProjectPortfolioSort: String, CaseIterable, Identifiable {
    case risk
    case progress
    case due

    var id: String { rawValue }

    var title: String {
        switch self {
        case .risk:
            "Risk"
        case .progress:
            "Progress"
        case .due:
            "Next Due"
        }
    }
}

struct ProjectsPortfolioOverview: View {
    @ObservedObject var viewModel: ProjectBoardViewModel
    let smartLists: [SmartList]
    let onOpenProject: (Int64) -> Void
    let onOpenArchivedProject: (Int64) -> Void
    let onCreateProject: () -> Void
    let onOpenSmartList: (SmartList) -> Void
    let onCreateSmartList: () -> Void
    let onDeleteSmartList: (SmartList) -> Void
    @State private var filter: ProjectPortfolioFilter = .active
    @State private var sort: ProjectPortfolioSort = .risk

    @Environment(\.suisuiWidthClass) private var widthClass

    private var summaries: [ProjectPortfolioSummary] {
        sorted(matching(filter))
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                SuisuiScreenHeader("Projects") {
                    newProjectButton
                }
                HStack(alignment: .center, spacing: SuisuiSpacing.md) {
                    filterBar
                    Spacer(minLength: SuisuiSpacing.sm)
                    sortMenu
                }

                if summaries.isEmpty, archivedProjects.isEmpty {
                    emptyState
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, SuisuiSpacing.xl)
                } else {
                    projectGrid
                    if sort == .risk, let portfolioRankingRuleDescription {
                        Text(portfolioRankingRuleDescription)
                            .font(SuisuiTypography.metadata)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("projects-portfolio-ranking-rule")
                    }
                }

                if !archivedProjects.isEmpty { archivedProjectList }
                smartListSection
            }
            .padding(.vertical, SuisuiSpacing.xl)
            .suisuiPageColumn(spansRail: widthClass == .wide)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("projects-portfolio-overview")
        .accessibilityLabel("Projects portfolio overview")
        .accessibilityHint("Compares local project progress, risk, due dates, and next actions.")
        // Coming back from a finished project returns to the list it was in.
        .onAppear { filter = viewModel.showsArchivedProjects ? .completed : .active }
        .onChange(of: filter) { _, filter in
            // Archived projects are loaded only while someone looks at them.
            let showsArchived = filter == .completed
            if viewModel.showsArchivedProjects != showsArchived {
                viewModel.setShowsArchivedProjects(showsArchived)
            }
        }
    }

    private var newProjectButton: some View {
        Button(action: onCreateProject) {
            Label("New Project", systemImage: "plus")
        }
        .buttonStyle(.suisuiSecondary)
        .accessibilityIdentifier("project-board-add-project")
        .accessibilityHint("Creates a new local project and selects it.")
    }

    @ViewBuilder
    private var emptyState: some View {
        switch filter {
        case .active:
            ContentUnavailableView {
                Label("No Projects", systemImage: "square.grid.2x2")
            } description: {
                Text("Group tasks that belong together, such as a trip or a launch.")
            }
        case .overdue:
            ContentUnavailableView("Nothing is overdue", systemImage: "checkmark.circle")
        case .completed:
            ContentUnavailableView("No finished projects yet", systemImage: "archivebox")
        }
    }

    /// Saved filters across every project. They follow the cards because most
    /// people open a project, and only some want their own views.
    private var smartListSection: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack {
                Text("Smart Lists")
                    .font(SuisuiTypography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: SuisuiSpacing.sm)
                Button("New Smart List…", action: onCreateSmartList)
                    .buttonStyle(.suisuiSecondary)
                    .accessibilityIdentifier("projects-add-smart-list")
                    .accessibilityHint("Creates a saved filter for tasks.")
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 200), spacing: SuisuiSpacing.md, alignment: .top)],
                alignment: .leading,
                spacing: SuisuiSpacing.md
            ) {
                ForEach(smartLists) { smartListButton($0) }
            }
        }
        .padding(.top, SuisuiSpacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("projects-smart-lists")
    }

    private func smartListButton(_ smartList: SmartList) -> some View {
        // Fixed names stay localizable; user-authored names stay verbatim.
        let title = smartList.isPreset ? localizedDisplay(smartList.name) : smartList.name
        return Button { onOpenSmartList(smartList) } label: {
            Label {
                Text(verbatim: title)
                    .lineLimit(1)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(SuisuiBrand.soloBlue)
            }
            .font(SuisuiTypography.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .soloCard()
            .contentShape(RoundedRectangle(cornerRadius: SuisuiRadius.card))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier("projects-smart-list-\(smartList.id)")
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

    /// Progress means nothing once a project is put away, so these are plain rows.
    private var archivedProjects: [ProjectBoardProject] {
        filter == .completed ? viewModel.snapshot.projects.filter(\.isArchived) : []
    }

    private var archivedProjectList: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("Archived")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(archivedProjects) { project in
                Button { onOpenArchivedProject(project.id) } label: {
                    HStack(spacing: SuisuiSpacing.sm) {
                        Image(systemName: "archivebox")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(verbatim: project.title)
                            .lineLimit(1)
                        Spacer(minLength: SuisuiSpacing.sm)
                        Text(verbatim: localizedTaskCount(project.taskCount))
                            .font(SuisuiTypography.metadata)
                            .foregroundStyle(.secondary)
                    }
                    .font(SuisuiTypography.body)
                    .soloCard()
                    .contentShape(RoundedRectangle(cornerRadius: SuisuiRadius.card))
                }
                .buttonStyle(.plain)
                .help(project.title)
                .accessibilityIdentifier("projects-archived-\(project.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-board-show-archived")
    }

    /// Cards open their project directly. A summary rail used to sit beside
    /// them and repeat what the project's own overview shows one click later.
    private var projectGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 260), spacing: SuisuiSpacing.md, alignment: .top)],
            alignment: .leading,
            spacing: SuisuiSpacing.md
        ) {
            ForEach(summaries) { summary in
                let milestone = nextMilestone(for: summary)
                ProjectPortfolioCard(
                    summary: summary,
                    nextMilestoneTitle: milestone?.title,
                    nextMilestoneDueAt: milestone?.dueAt,
                    onOpen: { onOpenProject(summary.projectID) }
                )
                // A task dragged from another window lands in this project.
                .dropDestination(for: String.self) { rawIDs, _ in
                    viewModel.moveDroppedTasks(ids: rawIDs, toProjectID: summary.projectID)
                }
            }
        }
    }

    private func nextMilestone(for summary: ProjectPortfolioSummary) -> ProjectBoardMilestone? {
        viewModel.snapshot.projects.first { $0.id == summary.projectID }?
            .milestones
            .filter { !$0.isCompleted }
            .sorted { ($0.dueAt ?? "9999") < ($1.dueAt ?? "9999") }
            .first
    }

    private var portfolioRankingRuleDescription: String? {
        summaries.first.map {
            String(localized: String.LocalizationValue($0.localHealthRuleDescription))
        }
    }

    private var filterBar: some View {
        SuisuiChoiceBar(
            choices: ProjectPortfolioFilter.allCases.map {
                .init(
                    value: $0,
                    title: filterTitle(for: $0),
                    identifier: "projects-portfolio-filter-\($0.rawValue)"
                )
            },
            selection: $filter
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("projects-portfolio-filter")
        .accessibilityLabel("Project Filter")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort Projects", selection: $sort) {
                ForEach(ProjectPortfolioSort.allCases) { sort in
                    Text(LocalizedStringKey(sort.title)).tag(sort)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .buttonStyle(.suisuiSecondary)
        .fixedSize()
        .help("Sort projects")
        .accessibilityIdentifier("projects-portfolio-sort")
    }

    /// Archived projects are not loaded up front, so their total would be a guess.
    private func filterTitle(for filter: ProjectPortfolioFilter) -> String {
        let title = localizedDisplay(filter.title)
        guard filter != .completed else { return title }
        return "\(title) (\(matching(filter).count))"
    }

    private func matching(_ filter: ProjectPortfolioFilter) -> [ProjectPortfolioSummary] {
        viewModel.derivedReadModels.projectPortfolioSummaries.filter { summary in
            switch filter {
            case .active: summary.health != .completed
            case .overdue: summary.overdueTaskCount > 0
            case .completed: summary.health == .completed
            }
        }
    }

    private func sorted(_ summaries: [ProjectPortfolioSummary]) -> [ProjectPortfolioSummary] {
        switch sort {
        case .risk:
            return summaries
        case .progress:
            return summaries.sorted {
                if $0.progress == $1.progress {
                    return $0.projectID > $1.projectID
                }
                return $0.progress < $1.progress
            }
        case .due:
            return summaries.sorted {
                ($0.nextDueAt ?? "9999-12-31") < ($1.nextDueAt ?? "9999-12-31")
            }
        }
    }
}

private struct ProjectPortfolioCard: View {
    let summary: ProjectPortfolioSummary
    let nextMilestoneTitle: String?
    let nextMilestoneDueAt: String?
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                Text(summary.title)
                    .font(SuisuiTypography.sectionTitle)
                    .lineLimit(2)
                    .truncationMode(.tail)

                HStack(spacing: SuisuiSpacing.sm) {
                    ProgressView(value: summary.progress)
                        .tint(summary.health == .completed ? SuisuiTone.positive.color : SuisuiBrand.soloBlue)
                    Text(percentLabel)
                        .font(SuisuiTypography.metadata.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text(nextActionTitle)
                    .font(SuisuiTypography.body)
                    .lineLimit(2)
                    .truncationMode(.tail)

                // A healthy project needs no status line.
                if let riskReason {
                    Label(riskReason, systemImage: summary.health.systemImage)
                        .font(SuisuiTypography.metadata.weight(.medium))
                        .foregroundStyle(summary.health.tint)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .soloCard()
            .contentShape(RoundedRectangle(cornerRadius: SuisuiRadius.card))
        }
        .buttonStyle(.plain)
        .help(summary.title)
        .accessibilityIdentifier("projects-portfolio-open-\(summary.projectID)")
        .accessibilityLabel(localizedDisplay("Project %@", summary.title))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(localizedDisplay("Opens this project without changing task status."))
    }

    private var percentLabel: String {
        "\(Int((summary.progress * 100).rounded()))%"
    }

    private var localizedHealthTitle: String {
        localizedDisplay(summary.health.title)
    }

    private var milestoneLabel: String? {
        guard let nextMilestoneTitle else {
            return nil
        }
        guard let nextMilestoneDueAt else {
            return nextMilestoneTitle
        }
        return "\(nextMilestoneTitle) · \(dayLabel(nextMilestoneDueAt))"
    }

    /// Core words the empty case in English; a task title is never translated.
    private var nextActionTitle: String {
        summary.openTaskCount == 0 ? localizedDisplay("No open tasks") : summary.nextActionTitle
    }

    private var accessibilityValue: String {
        [
            localizedHealthTitle,
            percentLabel,
            riskReason,
            nextActionTitle,
            summary.nextDueAt.map(dayLabel),
            milestoneLabel.map { localizedDisplay("Next milestone %@", $0) }
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    /// Only a project that needs attention explains why; a healthy or finished
    /// one already says so in its health label.
    private var riskReason: String? {
        var reasons: [String] = []
        if summary.blockedTaskCount > 0 {
            reasons.append(localizedDisplay("%d blocked", summary.blockedTaskCount))
        }
        if summary.overdueTaskCount > 0 {
            reasons.append(localizedDisplay("%d overdue", summary.overdueTaskCount))
        }
        if !reasons.isEmpty {
            return reasons.joined(separator: ", ")
        }
        switch summary.health {
        case .completed, .onTrack:
            return nil
        case .attention:
            return localizedDisplay("Progress is below 25% with open work.")
        case .atRisk:
            return localizedDisplay("Local risk rule detected schedule pressure.")
        }
    }

    private func dayLabel(_ dueAt: String) -> String {
        SuisuiTimestampDisplay.dayLabel(dueAt, locale: localizedDisplayLocale())
    }
}

struct ProjectBoardDetail: View {
    let project: ProjectBoardProject
    @Binding var displayMode: ProjectBoardDisplayMode
    @ObservedObject var viewModel: ProjectBoardViewModel
    var onOpenProjectInspector: () -> Void = {}
    var onOpenTaskInspector: (Int64) -> Void = { _ in }
    @State private var composingStatus: ProjectTaskStatus?

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            HStack(alignment: .top, spacing: SuisuiSpacing.md) {
                ProjectHeaderSummary(project: project)
                Spacer(minLength: SuisuiSpacing.md)
                editProjectButton
            }

            if let integrationStatusMessage = viewModel.integrationStatusMessage {
                Label(integrationStatusMessage, systemImage: "arrow.left.arrow.right.circle")
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("project-board-integration-status")
            }

            if project.isArchived {
                ArchivedProjectReadOnlyState()
            } else {
                displayModeBar
                switch displayMode {
                case .overview:
                    ProjectDetailOverview(
                        project: project,
                        viewModel: viewModel,
                        onOpenTaskInspector: onOpenTaskInspector
                    )
                case .board:
                    ProjectKanbanBoard(
                        project: project,
                        composingStatus: $composingStatus,
                        viewModel: viewModel,
                        onOpenTaskInspector: onOpenTaskInspector
                    )
                case .flow:
                    ProjectTaskFlow(
                        tasks: project.tasks,
                        selectedTaskID: viewModel.selectedTaskID,
                        onToggleCompletion: { viewModel.toggleTaskCompletion(id: $0) },
                        onOpenTaskInspector: onOpenTaskInspector
                    )
                case .list:
                    ProjectTaskList(
                        project: project,
                        viewModel: viewModel,
                        onOpenTaskInspector: onOpenTaskInspector
                    )
                }
            }
        }
        .padding(.top, SuisuiSpacing.xl)
        .suisuiPageColumn(fillsWindow: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-board-detail")
        .accessibilityLabel("Project board for \(project.title)")
        .accessibilityHint("Review project tasks, open a task card, then use the inspector for edits.")
        .onChange(of: project.isArchived) { _, isArchived in
            if isArchived {
                composingStatus = nil
                viewModel.selectedTaskID = nil
            }
        }
    }

    private var displayModeBar: some View {
        SuisuiChoiceBar(
            choices: ProjectBoardDisplayMode.allCases.map { mode in
                .init(
                    value: mode,
                    title: localizedDisplay(mode.label),
                    identifier: "project-display-mode-\(mode.rawValue)"
                )
            },
            selection: $displayMode
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Project view actions")
        .accessibilitySortPriority(1)
    }

    private var editProjectButton: some View {
        Button(action: onOpenProjectInspector) {
            Label("Edit Project", systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.suisuiSecondary)
        .fixedSize()
        .help("Open project details")
        .accessibilityIdentifier("project-header-open-inspector")
        .accessibilityHint("Opens this project's editable details in the inspector.")
    }
}

private struct ArchivedProjectReadOnlyState: View {
    var body: some View {
        ContentUnavailableView(
            "Archived Project",
            systemImage: "archivebox",
            description: Text("Restore this project to edit tasks or include it in active deadline summaries.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ProjectDetailOverview: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    let onOpenTaskInspector: (Int64) -> Void

    var body: some View {
        CockpitPage(ownsPageColumn: false) {
            ProjectProgressOverview(project: project)
            ProjectTaskSnapshotSection(
                project: project,
                onToggleCompletion: { viewModel.toggleTaskCompletion(id: $0) },
                onOpenTaskInspector: onOpenTaskInspector
            )
            ProjectTimelineSection(project: project)
            ProjectMilestoneSection(project: project, viewModel: viewModel)
            ProjectArtifactSection(project: project, viewModel: viewModel)
                .id(project.id)
        } rail: {
            ProjectLocalSuggestionPanel(
                project: project,
                viewModel: viewModel,
                onOpenTaskInspector: onOpenTaskInspector
            )
            ProjectAssistantPanel(project: project, viewModel: viewModel)
        }
    }
}

private struct ProjectProgressOverview: View {
    let project: ProjectBoardProject

    private var completedCount: Int {
        project.tasks.filter { $0.status == .done }.count
    }

    private var blockedCount: Int {
        project.tasks.filter { $0.status == .blocked }.count
    }

    private var progress: Double {
        guard project.taskCount > 0 else {
            return 0
        }
        return Double(completedCount) / Double(project.taskCount)
    }

    var body: some View {
        ProjectOverviewPanel(title: "Progress") {
            HStack(spacing: SuisuiSpacing.md) {
                ProgressView(value: progress)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(SuisuiTypography.sectionTitle.monospacedDigit())
            }
            // The screen title already counts open and total work.
            if blockedCount > 0 {
                Label(
                    localizedDisplay("%d blocked", blockedCount),
                    systemImage: ProjectTaskStatus.blocked.systemImage
                )
                .font(SuisuiTypography.metadata.weight(.medium))
                .foregroundStyle(ProjectTaskStatus.blocked.tint)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-overview-progress")
    }
}

private struct ProjectTaskSnapshotSection: View {
    let project: ProjectBoardProject
    let onToggleCompletion: (Int64) -> Void
    let onOpenTaskInspector: (Int64) -> Void

    private var openTasks: [ProjectBoardTask] {
        project.tasks
            .filter { $0.status != .done }
            .sorted { lhs, rhs in
                switch (lhs.dueAt, rhs.dueAt) {
                case let (lhsDue?, rhsDue?) where lhsDue != rhsDue:
                    return lhsDue < rhsDue
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.id > rhs.id
                }
            }
    }

    var body: some View {
        ProjectOverviewPanel(title: "Tasks") {
            if openTasks.isEmpty {
                Text("No open tasks")
                    .font(SuisuiTypography.body)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(openTasks.prefix(5)) { task in
                        ProjectBoardTaskRow(
                            task: task,
                            openIdentifier: "project-overview-task-open-\(task.id)",
                            onToggleCompletion: { onToggleCompletion(task.id) },
                            onOpen: { onOpenTaskInspector(task.id) }
                        )
                    }
                }
            }
        }
    }
}

private struct ProjectMilestoneSection: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    @State private var milestoneTitle = ""
    @State private var milestoneDueAt = ""
    @State private var isAdding = false

    private var orderedMilestones: [ProjectBoardMilestone] {
        project.milestones.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted && rhs.isCompleted
            }
            let lhsDue = lhs.dueAt ?? "9999"
            let rhsDue = rhs.dueAt ?? "9999"
            if lhsDue == rhsDue {
                return lhs.id < rhs.id
            }
            return lhsDue < rhsDue
        }
    }

    var body: some View {
        ProjectOverviewPanel(
            title: "Milestones",
            form: project.isArchived ? nil : ProjectOverviewPanelForm(
                title: "Add Milestone",
                identifier: "project-milestone-show-form",
                isPresented: $isAdding
            )
        ) {
            if isAdding {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    milestoneTitleField
                    milestoneDueField
                    addButton
                }
            }

            if orderedMilestones.isEmpty {
                Text("No milestones yet")
                    .font(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(orderedMilestones.prefix(6)) { milestone in
                    HStack(spacing: SuisuiSpacing.sm) {
                        TaskCompletionButton(
                            isDone: milestone.isCompleted,
                            taskTitle: milestone.title,
                            identifier: "project-milestone-complete-\(milestone.id)"
                        ) {
                            _ = viewModel.completeProjectMilestone(id: milestone.id, projectID: project.id)
                        }
                        .disabled(project.isArchived || milestone.isCompleted)
                        .help("Complete milestone")
                        .accessibilityLabel("Complete milestone \(milestone.title)")
                        .accessibilityHint("Marks this local project milestone as complete.")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(milestone.title)
                                .font(SuisuiTypography.body.weight(.medium))
                                .lineLimit(2)
                                .truncationMode(.tail)
                            Text(milestoneDueLabel(milestone.dueAt))
                                .font(SuisuiTypography.metadata)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, SuisuiSpacing.sm)
                    .accessibilityIdentifier("project-milestone-row-\(milestone.id)")
                }
            }
        }
    }

    private func milestoneDueLabel(_ dueAt: String?) -> String {
        guard let dueAt else {
            return localizedDisplay("No due date")
        }
        return SuisuiTimestampDisplay.dayLabel(dueAt, locale: localizedDisplayLocale())
    }

    private func addMilestone() {
        guard viewModel.createProjectMilestone(
            title: milestoneTitle,
            dueAt: milestoneDueAt,
            projectID: project.id
        ) != nil else {
            return
        }
        milestoneTitle = ""
        milestoneDueAt = ""
    }

    private var milestoneTitleField: some View {
        TextField("Milestone title", text: $milestoneTitle)
            .textFieldStyle(.roundedBorder)
            .onSubmit(addMilestone)
            .accessibilityIdentifier("project-milestone-title")
            .accessibilityLabel("Milestone title")
            .accessibilityHint("Enter a local milestone title for this project.")
    }

    private var milestoneDueField: some View {
        OptionalDayPicker(
            title: "Due date",
            day: $milestoneDueAt,
            identifier: "project-milestone-due",
            hint: "Optional local milestone due date."
        )
    }

    private var addButton: some View {
        Button(action: addMilestone) {
            Label("Add Milestone", systemImage: "plus")
        }
        .disabled(project.isArchived || milestoneTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("project-milestone-add")
        .accessibilityHint("Adds a local milestone without creating a task.")
    }
}

private struct ProjectArtifactSection: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    @State private var artifactPath = ""
    @State private var isAdding = false
    @State private var checking: ProjectBoardArtifact?
    @State private var comparison: LocalizedStringKey?

    var body: some View {
        ProjectOverviewPanel(
            title: "Artifacts",
            form: project.isArchived ? nil : ProjectOverviewPanelForm(
                title: "Track Artifact",
                identifier: "project-artifact-show-form",
                isPresented: $isAdding
            )
        ) {
            if isAdding {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    artifactPathField
                    trackArtifactButton
                }
            }

            if project.artifacts.isEmpty {
                Text("No tracked artifacts linked to this project")
                    .font(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(project.artifacts.prefix(4)) { artifact in
                    HStack(spacing: SuisuiSpacing.sm) {
                        Image(systemName: artifact.createdState.systemImage)
                            .font(.title3)
                            .foregroundStyle(artifact.createdState.tint)
                            .frame(width: 32)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(URL(fileURLWithPath: artifact.expectedPath).lastPathComponent)
                                .font(SuisuiTypography.body.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(artifact.expectedPath)
                            Text(LocalizedStringKey(artifact.createdState.label))
                                .font(SuisuiTypography.metadata)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if project.hasWorkspaceBookmark, !project.isArchived, artifact.taskID == nil {
                            Button {
                                checking = artifact
                            } label: {
                                Label("Check link history", systemImage: "clock.arrow.circlepath")
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .disabled(checking != nil)
                            .help("Check link history")
                            .accessibilityIdentifier("project-artifact-history-\(artifact.id)")
                            .accessibilityLabel("Check link history")
                            .accessibilityHint("Checks whether this file was linked 24 hours ago without reading its contents.")
                        }
                        artifactRemoveButton(for: artifact)
                    }
                }
            }
        }
        .onChange(of: project) {
            checking = nil
            comparison = nil
        }
        .task(id: checking) {
            guard let artifact = checking else { return }
            defer { if !Task.isCancelled { checking = nil } }
            do {
                let existed = try await viewModel.wasArtifactLinkedYesterday(projectID: project.id, artifact: artifact)
                guard !Task.isCancelled, checking == artifact else { return }
                comparison = existed ? "This link was already registered 24 hours ago." : "This link was registered in the last 24 hours."
            } catch {
                guard !Task.isCancelled, checking == artifact else { return }
                comparison = "Could not verify this link. Check the project folder permission and the linked file."
            }
        }
        .alert("Check link history", isPresented: Binding(
            get: { comparison != nil }, set: { if !$0 { comparison = nil } }
        )) {
            Button("Close", role: .cancel) {}
        } message: {
            if let comparison { Text(comparison) }
        }
    }

    private func trackArtifact() {
        guard viewModel.createProjectArtifact(expectedPath: artifactPath, projectID: project.id) != nil else {
            return
        }
        artifactPath = ""
    }

    private var artifactPathField: some View {
        TextField("Expected artifact path", text: $artifactPath)
            .textFieldStyle(.roundedBorder)
            .onSubmit(trackArtifact)
            .accessibilityIdentifier("project-artifact-path")
            .accessibilityLabel("Track artifact path")
            .accessibilityHint("Enter an absolute local path to track as an expected project artifact.")
    }

    private var trackArtifactButton: some View {
        Button(action: trackArtifact) {
            Label("Track Artifact", systemImage: "link.badge.plus")
        }
        .disabled(project.isArchived || artifactPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("project-artifact-track")
        .accessibilityLabel("Track artifact link")
        .accessibilityHint("Adds an expected artifact link to the selected project in the local Suisui database.")
    }

    private func artifactRemoveButton(for artifact: ProjectBoardArtifact) -> some View {
        Button {
            _ = viewModel.deleteProjectArtifact(id: artifact.id, projectID: project.id)
        } label: {
            Text("Remove")
        }
        .buttonStyle(.suisuiSecondary)
        .controlSize(.small)
        .disabled(project.isArchived)
        .help("Remove artifact link without deleting the local file")
        .accessibilityIdentifier("project-artifact-remove-\(artifact.id)")
        .accessibilityLabel("Remove artifact link")
        .accessibilityHint("Removes this local Suisui artifact link without deleting the file.")
    }
}

private struct ProjectTimelineSection: View {
    let project: ProjectBoardProject

    private var calendar: Calendar {
        VisualEvidenceRuntimeContext.runtimeCalendar()
    }

    private var referenceDate: Date {
        VisualEvidenceRuntimeContext.referenceDate()
    }

    private var timelineItems: [ProjectTimelineItem] {
        project.tasks.compactMap { $0.dueAt.map(ProjectTimelineItem.task) }
            + project.milestones.compactMap { $0.dueAt.map(ProjectTimelineItem.milestone) }
    }

    private var weekDays: [ProjectTimelineWeekDay] {
        ProjectTimelineWeekDay.make(
            items: timelineItems,
            from: referenceDate,
            calendar: calendar
        )
    }

    var body: some View {
        // The tasks and milestones themselves are listed in the sections
        // around this one; the strip only answers "which day is busy".
        ProjectOverviewPanel(title: "Next 7 days") {
            ProjectTimelineWeekStrip(days: weekDays)
                .accessibilityIdentifier("project-timeline-week")

            if timelineItems.isEmpty {
                Text("No due dates yet")
                    .font(SuisuiTypography.body)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ProjectTimelineWeekDay: Identifiable {
    let date: Date
    let dateKey: String
    let weekdayLabel: String
    let dayNumber: String
    let isToday: Bool
    let taskCount: Int
    let milestoneCount: Int

    var id: String { dateKey }

    var itemCount: Int { taskCount + milestoneCount }

    static func make(
        items: [ProjectTimelineItem],
        from referenceDate: Date,
        calendar: Calendar,
        dayCount: Int = 7
    ) -> [ProjectTimelineWeekDay] {
        let start = calendar.startOfDay(for: referenceDate)
        let locale = localizedDisplayLocale()
        return (0..<dayCount).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else {
                return nil
            }
            let dateKey = SuisuiTimestampDisplay.dayKey(date, calendar: calendar)
            let matching = items.filter { item in
                guard let dueDate = SuisuiTimestampDisplay.parse(item.dueAt)?.date else {
                    return false
                }
                return calendar.isDate(dueDate, inSameDayAs: date)
            }
            return ProjectTimelineWeekDay(
                date: date,
                dateKey: dateKey,
                weekdayLabel: SuisuiTimestampDisplay.weekdayAndDay(
                    date,
                    calendar: calendar,
                    locale: locale
                ),
                dayNumber: String(calendar.component(.day, from: date)),
                isToday: offset == 0,
                taskCount: matching.filter { !$0.isMilestone }.count,
                milestoneCount: matching.filter(\.isMilestone).count
            )
        }
    }
}

private struct ProjectTimelineWeekStrip: View {
    let days: [ProjectTimelineWeekDay]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days) { day in
                VStack(spacing: 4) {
                    Text(shortWeekday(day.date))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(day.dayNumber)
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(day.isToday ? Color.white : Color.primary)
                        .frame(width: 24, height: 24)
                        .background(
                            day.isToday
                                ? AnyShapeStyle(SuisuiBrand.soloBlue)
                                : AnyShapeStyle(SuisuiSurface.groupedContent.opacity(0.001)),
                            in: Circle()
                        )
                    HStack(spacing: 2) {
                        if day.taskCount > 0 {
                            Circle()
                                .fill(SuisuiBrand.soloBlue)
                                .frame(width: 5, height: 5)
                        }
                        if day.milestoneCount > 0 {
                            Circle()
                                .fill(SuisuiTone.caution.color)
                                .frame(width: 5, height: 5)
                        }
                        if day.itemCount == 0 {
                            Circle()
                                .fill(SuisuiTone.neutral.color.opacity(0.35))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .frame(height: 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    day.itemCount > 0
                        ? AnyShapeStyle(SuisuiBrand.soloBlue.opacity(0.06))
                        : AnyShapeStyle(SuisuiSurface.groupedContent.opacity(0.001)),
                    in: RoundedRectangle(cornerRadius: SuisuiRadius.control, style: .continuous)
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(
                    format: String(localized: "Timeline day %@"),
                    day.weekdayLabel
                ))
                .accessibilityValue(weekDayAccessibilityValue(day))
                .accessibilityIdentifier("project-timeline-week-day-\(day.dateKey)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Next 7 days")
    }

    private func shortWeekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = VisualEvidenceRuntimeContext.runtimeCalendar()
        formatter.locale = localizedDisplayLocale()
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter.string(from: date)
    }

    private func weekDayAccessibilityValue(_ day: ProjectTimelineWeekDay) -> String {
        var parts: [String] = []
        if day.taskCount > 0 {
            parts.append(localizedCount(day.taskCount, one: "%d task", other: "%d tasks"))
        }
        if day.milestoneCount > 0 {
            parts.append(localizedCount(day.milestoneCount, one: "%d milestone", other: "%d milestones"))
        }
        if parts.isEmpty {
            return String(localized: "No due items")
        }
        return parts.joined(separator: ", ")
    }
}

private enum ProjectTimelineItem {
    case task(dueAt: String)
    case milestone(dueAt: String)

    var dueAt: String {
        switch self {
        case .task(let dueAt), .milestone(let dueAt):
            dueAt
        }
    }

    var isMilestone: Bool {
        if case .milestone = self {
            return true
        }
        return false
    }
}

private struct ProjectAssistantPanel: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    @State private var question = ""

    var body: some View {
        ProjectOverviewPanel(title: "Assistant") {
            questionField
            askButton

            if let answer = viewModel.projectAssistantAnswer, answer.projectID == project.id {
                Text(answer.message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-assistant-answer")

                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Text(answer.suggestedActionTitle)
                        .font(.body.weight(.semibold))

                    Button {
                        _ = viewModel.prepareProjectAssistantSuggestedActionForReview(projectID: project.id)
                    } label: {
                        Label("Review Action", systemImage: "doc.text.magnifyingglass")
                    }
                    .help("Prepare suggested action for review")
                    .accessibilityIdentifier("project-assistant-review-action")
                    .accessibilityHint("Prepares the local assistant suggestion for review without writing task status.")
                }
            } else {
                Text("Ask for a local next step without contacting an external LLM.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            if let draft = viewModel.projectAssistantReviewDraft, draft.projectID == project.id {
                Label(draft.suggestedActionTitle, systemImage: "doc.badge.clock")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("project-assistant-review-draft")
            }
        }
    }

    private func ask() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }
        _ = viewModel.answerProjectAssistantQuestion(trimmed, projectID: project.id)
    }

    private var questionField: some View {
        TextField("Ask about this project", text: $question)
            .textFieldStyle(.roundedBorder)
            .onSubmit(ask)
            .accessibilityIdentifier("project-assistant-question")
            .accessibilityLabel("Project assistant question")
            .accessibilityHint("Asks the local project assistant for a next step without external LLM execution.")
    }

    private var askButton: some View {
        Button(action: ask) {
            Label("Ask", systemImage: "paperplane")
        }
        .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("project-assistant-ask")
        .accessibilityHint("Generates a local assistant answer for this project.")
    }
}

private struct ProjectLocalSuggestionPanel: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    let onOpenTaskInspector: (Int64) -> Void

    private var suggestedTask: ProjectBoardTask? {
        project.tasks.first { $0.status == .blocked }
            ?? project.tasks.first { $0.status != .done && $0.priority == .high }
            ?? project.tasks.filter { $0.status != .done }.sorted { ($0.dueAt ?? "9999") < ($1.dueAt ?? "9999") }.first
    }

    var body: some View {
        ProjectOverviewPanel(title: "Local Suggestions") {
            if let suggestedTask {
                Text(suggestionText(for: suggestedTask))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)

                // The panel narrows with the window; stack before titles truncate.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { actions(for: suggestedTask) }
                    VStack(alignment: .leading, spacing: 6) { actions(for: suggestedTask) }
                }
            } else {
                Text("No open work needs attention.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func actions(for suggestedTask: ProjectBoardTask) -> some View {
        Button {
            onOpenTaskInspector(suggestedTask.id)
        } label: {
            Label("Open Task", systemImage: "info.circle")
        }
        .help("Open the suggested task")
        .accessibilityIdentifier("project-local-suggestion-open-task")
        .accessibilityHint("Opens the suggested task in the inspector.")

        if suggestedTask.status == .blocked {
            Button {
                _ = viewModel.answerProjectAssistantQuestion("Review blocked task", projectID: project.id)
                _ = viewModel.prepareProjectAssistantSuggestedActionForReview(projectID: project.id)
            } label: {
                Label("Review Action", systemImage: "doc.text.magnifyingglass")
            }
            .help("Prepare suggested action for review")
            .accessibilityIdentifier("project-local-suggestion-review-action")
            .accessibilityHint("Prepares the suggested blocked task action for review without writing task status.")
        }
    }

    private func suggestionText(for task: ProjectBoardTask) -> String {
        if task.status == .blocked {
            return localizedDisplay("%@ is blocked. Resolve it before adding more work.", task.title)
        }
        if task.priority == .high {
            return localizedDisplay("%@ is high priority. Make it the next focused task.", task.title)
        }
        if let dueAt = task.dueAt {
            return localizedDisplay(
                "%@ is the next due task at %@.",
                task.title,
                SuisuiTimestampDisplay.dayLabel(dueAt, locale: localizedDisplayLocale())
            )
        }
        return localizedDisplay("Continue with %@.", task.title)
    }
}

/// Lets a panel keep its entry fields out of the way until they are asked for.
private struct ProjectOverviewPanelForm {
    let title: String
    let identifier: String
    let isPresented: Binding<Bool>
}

private struct ProjectOverviewPanel<Content: View>: View {
    let title: String
    var form: ProjectOverviewPanelForm?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            HStack(spacing: SuisuiSpacing.sm) {
                Text(LocalizedStringKey(title))
                    .font(SuisuiTypography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                if let form {
                    Spacer(minLength: SuisuiSpacing.sm)
                    Button(LocalizedStringKey(form.isPresented.wrappedValue ? "Close" : form.title)) {
                        form.isPresented.wrappedValue.toggle()
                    }
                    .buttonStyle(.suisuiSecondary)
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityIdentifier(form.identifier)
                }
            }
            content()
        }
        .soloCard()
    }
}

private struct ProjectHeaderSummary: View {
    let project: ProjectBoardProject

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.title)
                .font(SuisuiTypography.screenTitle)
                .lineLimit(2)
                .truncationMode(.tail)
                .help(project.title)

            HStack(spacing: SuisuiSpacing.sm) {
                Text(localizedProjectTaskCounts(project))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if project.isCompleted {
                    SuisuiStatusChip(text: localizedDisplay("Completed"), tone: .positive)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(project.title)
        .accessibilityValue(localizedProjectTaskCounts(project))
        .accessibilityAddTraits(.isHeader)
        .accessibilitySortPriority(3)
    }
}

private struct ProjectKanbanBoard: View {
    let project: ProjectBoardProject
    @Binding var composingStatus: ProjectTaskStatus?
    @ObservedObject var viewModel: ProjectBoardViewModel
    var onOpenTaskInspector: (Int64) -> Void = { _ in }
    @FocusState private var isBoardFocused: Bool
    /// The one column a narrow window shows. Nil until the user picks one.
    @State private var chosenStatus: ProjectTaskStatus?
    @Environment(\.suisuiWidthClass) private var widthClass

    private static let columnSpacing: CGFloat = SuisuiSpacing.md
    private static let columnMinWidth: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            if widthClass == .compact {
                statusBar
            }
            GeometryReader { proxy in
                ScrollView(widthClass == .compact ? .vertical : [.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: Self.columnSpacing) {
                        ForEach(visibleColumns) { column in
                            columnView(column)
                                .frame(width: columnWidth(available: proxy.size.width), alignment: .topLeading)
                        }
                    }
                    .padding(.bottom, SuisuiSpacing.xl)
                }
                .defaultScrollAnchor(.topLeading)
            }
        }
        // Keyboard-first task manipulation. The handler is scoped to the board
        // container so text editors outside it (task/project inspector) keep
        // their own focus and never route plain characters here. The inline
        // composer is the only editor inside this container, so its visibility
        // (composingStatus != nil) gates every shortcut.
        .focusable()
        .focusEffectDisabled()
        .focused($isBoardFocused)
        .onKeyPress(phases: .down) { keyPress in
            handleBoardKeyPress(keyPress)
        }
        .onChange(of: viewModel.selectedTaskID) { _, selectedTaskID in
            // Clicking a card should let J/K/E/D/1-3 work immediately, but the
            // board never steals focus while the inline composer is editing.
            if selectedTaskID != nil && composingStatus == nil {
                isBoardFocused = true
            }
            // J/K can walk into a column a narrow window is not showing.
            if let selectedBoardTask {
                chosenStatus = selectedBoardTask.status
            }
        }
        .help("Keyboard: J/K or arrows select tasks, E opens details, D completes, 1/2/3 set priority, ⌘Z undoes")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-kanban-board")
        .accessibilityLabel("Kanban board for \(project.title)")
        .accessibilityHint("Open a task card, use status controls, or move tasks between columns.")
        .accessibilitySortPriority(2)
    }

    /// Five columns do not fit a narrow window, so it shows one at a time.
    private var statusBar: some View {
        SuisuiChoiceBar(
            choices: project.columns.map { column in
                .init(
                    value: column.status,
                    title: "\(localizedDisplay(column.title)) \(column.tasks.count)",
                    identifier: "project-board-column-\(column.status.rawValue)"
                )
            },
            selection: Binding(
                get: { shownStatus },
                set: {
                    chosenStatus = $0
                    composingStatus = nil
                }
            )
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status")
    }

    private var shownStatus: ProjectTaskStatus {
        composingStatus
            ?? chosenStatus
            ?? project.columns.first { $0.status == .inProgress && !$0.tasks.isEmpty }?.status
            ?? project.columns.first { !$0.tasks.isEmpty }?.status
            ?? .backlog
    }

    private var visibleColumns: [ProjectBoardColumn] {
        widthClass == .compact ? project.columns.filter { $0.status == shownStatus } : project.columns
    }

    private func columnWidth(available: CGFloat) -> CGFloat {
        let count = CGFloat(max(visibleColumns.count, 1))
        let share = (available - Self.columnSpacing * (count - 1)) / count
        return max(Self.columnMinWidth, share.rounded(.down))
    }

    private func columnView(_ column: ProjectBoardColumn) -> some View {
        BoardColumnView(
            column: column,
            showsHeader: widthClass != .compact,
            addIdentifier: column.status == visibleColumns.first?.status
                ? "project-board-add-task"
                : "project-board-add-task-\(column.status.rawValue)",
            isComposing: composingStatus == column.status,
            selectedTaskID: viewModel.selectedTaskID,
            onStartComposing: { composingStatus = column.status },
            onCancelComposing: { composingStatus = nil },
            onCreateTask: { title, detail, priority, dueAt in
                viewModel.createTask(
                    title: title,
                    detail: detail,
                    projectID: project.id,
                    status: column.status,
                    priority: priority,
                    dueAt: dueAt
                )
                chosenStatus = column.status
                composingStatus = nil
            },
            onOpenTaskDetails: onOpenTaskInspector,
            onToggleCompletion: { viewModel.toggleTaskCompletion(id: $0) },
            onMoveTask: { taskID, status in
                viewModel.moveTask(id: taskID, to: status)
            },
            onMoveDroppedTasks: { rawIDs, status in
                viewModel.moveDroppedTasks(ids: rawIDs, to: status)
            }
        )
    }

    private var orderedTaskIDs: [Int64] {
        ProjectBoardKeyboardNavigation.orderedTaskIDs(in: project)
    }

    private func handleBoardKeyPress(_ keyPress: KeyPress) -> KeyPress.Result {
        // While the inline composer is open its text fields own every plain
        // character; ignoring here keeps typed letters out of board shortcuts.
        guard composingStatus == nil else {
            return .ignored
        }
        // ⌘Z board undo shares the container-focus guard with the letter
        // shortcuts: the board only receives keys while the window is key and
        // no text editor owns focus. When a text field is focused the standard
        // Edit > Undo item consumes ⌘Z before it ever reaches this handler.
        if keyPress.modifiers == [.command], keyPress.characters == "z" {
            return undoLastBoardOperation()
        }
        guard keyPress.modifiers.isEmpty else {
            return .ignored
        }

        switch keyPress.key {
        case .downArrow:
            return selectAdjacentTask(forward: true)
        case .upArrow:
            return selectAdjacentTask(forward: false)
        default:
            break
        }

        switch keyPress.characters {
        case "j":
            return selectAdjacentTask(forward: true)
        case "k":
            return selectAdjacentTask(forward: false)
        case "e":
            return openInspectorForSelectedTask()
        case "d":
            return completeSelectedTask()
        case "1":
            return setSelectedTaskPriority(.low)
        case "2":
            return setSelectedTaskPriority(.medium)
        case "3":
            return setSelectedTaskPriority(.high)
        default:
            return .ignored
        }
    }

    private func selectAdjacentTask(forward: Bool) -> KeyPress.Result {
        let targetTaskID = forward
            ? ProjectBoardKeyboardNavigation.nextTaskID(after: viewModel.selectedTaskID, in: orderedTaskIDs)
            : ProjectBoardKeyboardNavigation.previousTaskID(before: viewModel.selectedTaskID, in: orderedTaskIDs)
        guard let targetTaskID else {
            return .ignored
        }
        viewModel.selectedTaskID = targetTaskID
        return .handled
    }

    private func openInspectorForSelectedTask() -> KeyPress.Result {
        guard let selectedBoardTask else {
            return .ignored
        }
        onOpenTaskInspector(selectedBoardTask.id)
        return .handled
    }

    private func undoLastBoardOperation() -> KeyPress.Result {
        guard viewModel.canUndoBoardOperation else {
            return .ignored
        }
        viewModel.undoLastBoardOperation()
        return .handled
    }

    private func completeSelectedTask() -> KeyPress.Result {
        guard let task = selectedBoardTask else {
            return .ignored
        }
        guard task.status != .done else {
            return .handled
        }
        // Same recurrence-aware completion route as the card status controls.
        viewModel.moveTask(id: task.id, to: .done)
        return .handled
    }

    private func setSelectedTaskPriority(_ priority: ProjectTaskPriority) -> KeyPress.Result {
        guard let task = selectedBoardTask else {
            return .ignored
        }
        guard task.priority != priority else {
            return .handled
        }
        viewModel.updateSelectedTask(
            title: task.title,
            detail: task.detail,
            status: task.status,
            priority: priority,
            dueAt: task.dueAt,
            recurrence: task.recurrence
        )
        return .handled
    }

    private var selectedBoardTask: ProjectBoardTask? {
        guard let selectedTaskID = viewModel.selectedTaskID else {
            return nil
        }
        return project.tasks.first { $0.id == selectedTaskID }
    }
}

private struct BoardColumnView: View {
    let column: ProjectBoardColumn
    let showsHeader: Bool
    let addIdentifier: String
    let isComposing: Bool
    let selectedTaskID: Int64?
    let onStartComposing: () -> Void
    let onCancelComposing: () -> Void
    let onCreateTask: (String, String, ProjectTaskPriority, String?) -> Void
    let onOpenTaskDetails: (Int64) -> Void
    let onToggleCompletion: (Int64) -> Void
    let onMoveTask: (Int64, ProjectTaskStatus) -> Void
    let onMoveDroppedTasks: ([String], ProjectTaskStatus) -> Bool

    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if showsHeader {
                HStack(spacing: SuisuiSpacing.sm) {
                    Text(LocalizedStringKey(column.title))
                        .font(SuisuiTypography.body.weight(.semibold))
                    Text("\(column.tasks.count)")
                        .font(SuisuiTypography.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(localizedCount(column.tasks.count, one: "%d task", other: "%d tasks"))
                }
                .lineLimit(1)
                .padding(.horizontal, SuisuiSpacing.sm)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }

            if isComposing {
                InlineTaskComposer(
                    status: column.status,
                    onCancel: onCancelComposing,
                    onCreate: onCreateTask
                )
            } else {
                Button(action: onStartComposing) {
                    Label("Add Task", systemImage: "plus")
                        .font(SuisuiTypography.metadata.weight(.medium))
                        .foregroundStyle(SuisuiBrand.soloBlue)
                        .padding(.horizontal, SuisuiSpacing.sm)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add task to \(localizedDisplay(column.title))")
                .accessibilityLabel("Add task to \(localizedDisplay(column.title))")
                .accessibilityIdentifier(addIdentifier)
            }

            if isDropTargeted {
                Label("Drop to move to \(localizedDisplay(column.title))", systemImage: "arrow.down.doc")
                    .font(SuisuiTypography.metadata.weight(.medium))
                    .foregroundStyle(SuisuiBrand.soloBlue)
                    .lineLimit(2)
                    .padding(.horizontal, SuisuiSpacing.sm)
            }

            if column.tasks.isEmpty && !isComposing {
                Text("No tasks")
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, SuisuiSpacing.sm)
            }
            ForEach(column.tasks) { task in
                taskRow(task)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
        // A column is only a place until something is dragged over it.
        .background(
            isDropTargeted ? SuisuiBrand.soloBlue.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { rawIDs, _ in
            onMoveDroppedTasks(rawIDs, column.status)
        } isTargeted: { isTargeted in
            isDropTargeted = isTargeted
        }
    }

    private func taskRow(_ task: ProjectBoardTask) -> some View {
        BoardTaskCard(
            task: task,
            isSelected: selectedTaskID == task.id,
            onToggleCompletion: { onToggleCompletion(task.id) },
            onOpenDetails: { onOpenTaskDetails(task.id) },
            onMoveStatus: { status in onMoveTask(task.id, status) }
        )
        .draggable(String(task.id)) {
            BoardTaskDragPreview(task: task)
        }
        .dropDestination(for: String.self) { rawIDs, _ in
            onMoveDroppedTasks(rawIDs, column.status)
        }
        .contextMenu {
            taskContextMenu(for: task)
        }
    }

    @ViewBuilder
    private func taskContextMenu(for task: ProjectBoardTask) -> some View {
        Button {
            onOpenTaskDetails(task.id)
        } label: {
            Label("Open Details", systemImage: "info.circle")
        }

        Menu {
            ForEach(ProjectTaskStatus.allCases.filter { $0 != task.status }) { status in
                Button {
                    onMoveTask(task.id, status)
                } label: {
                    Label {
                        Text(LocalizedStringKey(status.title))
                    } icon: {
                        Image(systemName: status.systemImage)
                    }
                }
            }
        } label: {
            Label("Move To", systemImage: "arrow.right.arrow.left")
        }
    }
}

private struct InlineTaskComposer: View {
    let status: ProjectTaskStatus
    let onCancel: () -> Void
    let onCreate: (String, String, ProjectTaskPriority, String?) -> Void

    @State private var title = ""
    @State private var detail = ""
    @State private var priority: ProjectTaskPriority = .medium
    @State private var dueAt = ""
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            TextField("Task title", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .onSubmit(submit)
                .accessibilityIdentifier("inline-task-title")
                .accessibilityHint("Enter the task name before creating it in the local Suisui database.")

            TextField("Detail", text: $detail, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...3)
                .accessibilityIdentifier("inline-task-detail")
                .accessibilityHint("Optionally describe the task context.")

            Picker("Priority", selection: $priority) {
                ForEach(ProjectTaskPriority.allCases) { priority in
                    Text(LocalizedStringKey(priority.label)).tag(priority)
                }
            }
            .accessibilityIdentifier("inline-task-priority")
            .accessibilityHint("Sets the initial task priority.")

            OptionalDayPicker(
                title: "Due",
                day: $dueAt,
                identifier: "inline-task-due",
                hint: "Optionally enter a due date for the new local task."
            )

            HStack(spacing: SuisuiSpacing.sm) {
                Button("Add", action: submit)
                    .buttonStyle(.suisuiPrimary)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("Creates the task in the local Suisui database")
                    .accessibilityIdentifier("inline-task-create")
                    .accessibilityHint("Creates the task in the local Suisui database.")

                Button("Cancel", action: onCancel)
                    .buttonStyle(.suisuiSecondary)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("Cancels task creation and returns focus to the board column")
                    .accessibilityIdentifier("inline-task-cancel")
                    .accessibilityHint("Cancels task creation and returns focus to the board column.")
            }
            .controlSize(.small)
        }
        .soloCard()
        .onAppear {
            isTitleFocused = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inline-task-composer-\(status.rawValue)")
        .accessibilityLabel("New task in \(localizedDisplay(status.title))")
        .accessibilityHint("Create a local task in the \(localizedDisplay(status.title)) column without leaving the board.")
    }

    private func submit() {
        onCreate(
            title,
            detail,
            priority,
            dueAt.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        )
    }
}

private struct BoardTaskCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let task: ProjectBoardTask
    let isSelected: Bool
    let onToggleCompletion: () -> Void
    let onOpenDetails: () -> Void
    let onMoveStatus: (ProjectTaskStatus) -> Void
    @State private var isPointerHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack(alignment: .top, spacing: SuisuiSpacing.xs) {
                TaskCompletionButton(
                    isDone: task.status == .done,
                    taskTitle: task.title,
                    identifier: "project-task-completion-\(task.id)",
                    action: onToggleCompletion
                )
                Button(action: onOpenDetails) {
                    summary
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Open task \(task.title)")
                .accessibilityValue(task.suisuiAccessibilityMetadataValue)
                .accessibilityHint("Opens task details in the inspector. Task inspector fields can then be edited without dragging.")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("task-card-open-details-\(task.id)")
                .accessibilitySortPriority(2)
            }

            // A sibling of the button above, never inside it: nested buttons
            // are unreachable for VoiceOver.
            if isSelected {
                SelectedTaskContextPanel(task: task, onMoveStatus: onMoveStatus)
            }
        }
        .padding(SuisuiSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: SuisuiRadius.control, style: .continuous)
            ZStack {
                shape.fill(SuisuiSurface.groupedContent)
                if isSelected {
                    shape.stroke(SuisuiBorder.selected, lineWidth: 2)
                } else if isPointerHovered {
                    shape.stroke(SuisuiBorder.subtle)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { isPointerHovered = $0 }
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isPointerHovered)
        .accessibilityElement(children: .contain)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(task.title)
                .font(SuisuiTypography.body.weight(.medium))
                .strikethrough(task.status == .done)
                .lineLimit(3)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(task.title)
            if let supportingLine = task.suisuiSupportingLine {
                Text(verbatim: supportingLine)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(task.suisuiSupportingColor)
                    .lineLimit(2)
                    .accessibilityIdentifier("task-card-metadata-strip-\(task.id)")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// What only the chosen card shows: its description and where it can go next.
private struct SelectedTaskContextPanel: View {
    let task: ProjectBoardTask
    let onMoveStatus: (ProjectTaskStatus) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if !task.detail.isEmpty {
                Text(task.detail)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .help(task.detail)
            }

            TaskStatusMoveControls(task: task, onMove: onMoveStatus)
                .accessibilityIdentifier("task-status-move-controls")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selected-task-context-\(task.id)")
    }
}

private struct BoardTaskDragPreview: View {
    let task: ProjectBoardTask

    var body: some View {
        Text(task.title)
            .font(SuisuiTypography.body.weight(.medium))
            .lineLimit(2)
            .truncationMode(.tail)
            .padding(SuisuiSpacing.md)
            .frame(width: 220, alignment: .leading)
            .background(
                SuisuiSurface.groupedContent,
                in: RoundedRectangle(cornerRadius: SuisuiRadius.control, style: .continuous)
            )
    }
}

/// Names the column a task goes to, so nobody has to know the order of states.
private struct TaskStatusMoveControls: View {
    let task: ProjectBoardTask
    let onMove: (ProjectTaskStatus) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SuisuiSpacing.sm) { buttons }
            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) { buttons }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status controls for \(task.title)")
        .accessibilityHint("Moves the task between board columns.")
    }

    @ViewBuilder
    private var buttons: some View {
        if let previous = task.status.previousStatus {
            moveButton(to: previous, systemImage: "chevron.left")
        }
        if let next = task.status.nextStatus {
            moveButton(to: next, systemImage: "chevron.right")
        }
    }

    private func moveButton(to target: ProjectTaskStatus, systemImage: String) -> some View {
        Button {
            onMove(target)
        } label: {
            Label(localizedDisplay(target.title), systemImage: systemImage)
                .lineLimit(1)
        }
        .buttonStyle(.suisuiSecondary)
        .controlSize(.small)
        .fixedSize()
        .help(localizedDisplay("Move to %@", localizedDisplay(target.title)))
        .accessibilityIdentifier("task-status-move-\(target.rawValue)-\(task.id)")
        .accessibilityLabel(localizedDisplay("Move to %@", localizedDisplay(target.title)))
        .accessibilityHint("Changes \(task.title) status.")
    }
}

private struct ProjectTaskList: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    let onOpenTaskInspector: (Int64) -> Void

    @Environment(\.suisuiWidthClass) private var widthClass

    var body: some View {
        Group {
            if widthClass == .compact {
                // Four columns cannot be read side by side here.
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(project.tasks) { task in
                            ProjectBoardTaskRow(
                                task: task,
                                note: localizedDisplay(task.status.title),
                                isSelected: viewModel.selectedTaskID == task.id,
                                openIdentifier: "task-list-open-details-\(task.id)",
                                onToggleCompletion: { viewModel.toggleTaskCompletion(id: task.id) },
                                onOpen: { onOpenTaskInspector(task.id) }
                            )
                        }
                    }
                    .soloCard()
                    .padding(.bottom, SuisuiSpacing.xl)
                }
            } else {
                table
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-task-list")
        .accessibilityLabel("Project task list")
        .accessibilityHint("Lists the selected project's current tasks before creating, editing, executing, or deleting task content.")
    }

    private var table: some View {
        Table(project.tasks, selection: $viewModel.selectedTaskID) {
            TableColumn("Task") { task in
                HStack(spacing: SuisuiSpacing.xs) {
                    TaskCompletionButton(
                        isDone: task.status == .done,
                        taskTitle: task.title,
                        identifier: "project-task-completion-\(task.id)"
                    ) {
                        viewModel.toggleTaskCompletion(id: task.id)
                    }
                    Button {
                        onOpenTaskInspector(task.id)
                    } label: {
                        Text(task.title)
                            .font(SuisuiTypography.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(task.title)
                    .accessibilityIdentifier("task-list-open-details-\(task.id)")
                    .accessibilityLabel("Open details for \(task.title)")
                    .accessibilityHint("Opens the selected task in the inspector.")
                }
            }
            .width(min: 240, ideal: 420)

            TableColumn("Status") { task in
                Text(LocalizedStringKey(task.status.title))
            }

            TableColumn("Priority") { task in
                Text(LocalizedStringKey(task.priority.label))
                    .foregroundStyle(task.priority.color)
            }

            TableColumn("Due") { task in
                Text(localizedTaskDueLabel(task) ?? "")
                    .foregroundStyle(task.suisuiSupportingColor)
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
    }
}
