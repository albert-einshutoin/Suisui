import Foundation
import SuisuiCore
import SwiftUI

private struct InspectorCloseHeader: View {
    let title: LocalizedStringKey
    let closeTitle: LocalizedStringKey
    let closeHelp: String
    let closeAccessibilityIdentifier: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: SuisuiSpacing.md) {
            Text(title)
                .font(SuisuiTypography.sectionTitle)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: SuisuiSpacing.sm)

            InspectorCloseButton(
                closeTitle: closeTitle,
                closeHelp: closeHelp,
                accessibilityIdentifier: closeAccessibilityIdentifier,
                onClose: onClose
            )
        }
        .padding(.horizontal, SuisuiSpacing.lg)
        .padding(.vertical, SuisuiSpacing.md)
    }
}

private struct InspectorCloseButton: View {
    let closeTitle: LocalizedStringKey
    let closeHelp: String
    let accessibilityIdentifier: String
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            Label("Close", systemImage: "xmark")
        }
        .buttonStyle(.suisuiSecondary)
        .controlSize(.small)
        .keyboardShortcut(.escape, modifiers: [])
        .help(closeHelp)
        .accessibilityLabel(closeTitle)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

/// The save button stays at the bottom edge of the panel so an edit made in a
/// long form is never separated from the control that keeps it.
private struct InspectorSaveBar<SaveButton: View>: View {
    @ViewBuilder let saveButton: SaveButton

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            saveButton
        }
        .padding(.horizontal, SuisuiSpacing.lg)
        .padding(.vertical, SuisuiSpacing.md)
    }
}

struct ProjectInspectorView: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    let developmentTaskID: Int64?
    let onReviewDevelopmentAutomation: (ActionPlan) -> Void
    let onClose: () -> Void

    @State private var title: String
    @State private var workspacePathInput: String
    @State private var isConfirmingArchive = false
    @State private var isConfirmingDelete = false
    @State private var showsDeveloperTools: Bool

    init(
        project: ProjectBoardProject,
        viewModel: ProjectBoardViewModel,
        developmentTaskID: Int64?,
        onReviewDevelopmentAutomation: @escaping (ActionPlan) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.project = project
        self.viewModel = viewModel
        self.developmentTaskID = developmentTaskID
        self.onReviewDevelopmentAutomation = onReviewDevelopmentAutomation
        self.onClose = onClose
        _title = State(initialValue: project.title)
        _workspacePathInput = State(initialValue: project.workspacePath ?? "")
        // Folder and pull request tools stay folded for everyone who has not
        // connected a folder; a project already using them opens on them.
        _showsDeveloperTools = State(
            initialValue: project.hasWorkspaceDirectory || developmentTaskID != nil
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            InspectorCloseHeader(
                title: "Project Details",
                closeTitle: "Close Project Details",
                closeHelp: String(localized: "Close Project Details"),
                closeAccessibilityIdentifier: "project-inspector-close",
                onClose: onClose
            )

            projectForm

            InspectorSaveBar {
                Button {
                    viewModel.updateSelectedProject(title: title)
                } label: {
                    Label("Save Project", systemImage: "checkmark.circle")
                }
                .buttonStyle(.suisuiPrimary)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title == project.title)
                .keyboardShortcut("s", modifiers: [.command])
                .help("Saves edits to the selected project in the local Suisui database")
                .accessibilityIdentifier("project-inspector-save")
                .accessibilityHint("Saves edits to the selected project in the local Suisui database.")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-inspector")
        .accessibilityLabel("Project inspector for \(project.title)")
        .accessibilityHint("Edit, save, archive, restore, or delete the selected project.")
        .onAppear {
            refreshFields(from: project)
        }
        .onChange(of: project) { _, newProject in
            refreshFields(from: newProject)
        }
    }

    private var projectForm: some View {
        Form {
            Section {
                TextField("Title", text: $title)
                    .accessibilityIdentifier("project-inspector-title")
                LabeledContent("Status", value: statusText)
                LabeledContent("Tasks", value: localizedProjectTaskCounts(project))
                if !project.artifacts.isEmpty {
                    LabeledContent("Artifacts", value: "\(project.artifacts.count)")
                }
            }

            if let suggestion = ProjectInspectorSuggestion(project: project) {
                Section("Suggestion") {
                    ProjectInspectorSuggestionSection(
                        project: project,
                        suggestion: suggestion,
                        viewModel: viewModel
                    )
                }
            }

            Section {
                if let hint = completionHint {
                    Text(hint)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if project.isArchived {
                    Button {
                        viewModel.restoreSelectedProject()
                    } label: {
                        Label("Restore Project", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .help("Restores the selected project to active views in the local Suisui database")
                    .accessibilityIdentifier("project-inspector-restore")
                    .accessibilityHint("Restores the selected project to active views in the local Suisui database.")
                } else {
                    Button {
                        viewModel.completeSelectedProject()
                    } label: {
                        Label("Complete Project", systemImage: "checkmark.seal")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .disabled(project.isCompleted)
                    .help("Completes the selected project in the local Suisui database")
                    .accessibilityIdentifier("project-inspector-complete")
                    .accessibilityHint("Completes the selected project in the local Suisui database.")
                }
            }

            if receiptSnapshot.hasVisibleContent {
                Section("Project AI Activity") {
                    ExecutionReceiptHistoryInspectorSection(
                        snapshot: receiptSnapshot,
                        accessibilityIdentifier: "project-execution-receipts"
                    )
                }
            }

            Section {
                if isConfirmingArchive {
                    InspectorDestructiveConfirmation(
                        title: "Archive this project?",
                        message: "This hides the project from the active board and deadline summaries. Existing local tasks are kept in the Suisui database.",
                        confirmTitle: "Archive Project",
                        confirmSystemImage: "archivebox",
                        accessibilityIdentifier: "project-inspector-archive-confirmation",
                        confirmAction: archiveSelectedProjectAfterConfirmationDismissal,
                        cancelAction: { isConfirmingArchive = false }
                    )
                } else if !project.isArchived {
                    Button(role: .destructive) {
                        isConfirmingDelete = false
                        isConfirmingArchive = true
                    } label: {
                        Label("Archive Project", systemImage: "archivebox")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .help("Archives the selected project after confirmation")
                    .accessibilityIdentifier("project-inspector-archive")
                    .accessibilityHint("Archives the selected project after confirmation.")
                }

                if isConfirmingDelete {
                    InspectorDestructiveConfirmation(
                        title: "Delete this project?",
                        message: "This permanently removes the project, its local tasks, deadline rules, artifact links, calendar links, and reminder links from Suisui.",
                        confirmTitle: "Delete Project",
                        confirmSystemImage: "trash",
                        accessibilityIdentifier: "project-inspector-delete-confirmation",
                        confirmAction: deleteSelectedProjectAfterConfirmationDismissal,
                        cancelAction: { isConfirmingDelete = false }
                    )
                } else {
                    Button(role: .destructive) {
                        isConfirmingArchive = false
                        isConfirmingDelete = true
                    } label: {
                        Label("Delete Project", systemImage: "trash")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .keyboardShortcut(.delete, modifiers: [.command])
                    .help("Deletes the selected project after confirmation")
                    .accessibilityIdentifier("project-inspector-delete")
                    .accessibilityHint("Deletes the selected project after confirmation.")
                }
            }

            Section {
                Button {
                    showsDeveloperTools.toggle()
                } label: {
                    Label(
                        showsDeveloperTools ? "Hide Developer Tools" : "Show Developer Tools",
                        systemImage: showsDeveloperTools ? "chevron.down" : "chevron.right"
                    )
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("project-inspector-developer-toggle")
                .accessibilityHint("Connects a project folder and prepares branches, commits, and pull requests for review.")
            }

            if showsDeveloperTools {
                Section("Project Directory") {
                    LabeledContent("Current", value: project.workspaceDisplayName ?? localizedDisplay("Not set"))
                        .accessibilityIdentifier("project-workspace-current")

                    LocalPathSelectionField(
                        title: "Project directory path",
                        text: $workspacePathInput,
                        selectionKind: .directory,
                        accessibilityIdentifier: "project-workspace-path-input",
                        browseAccessibilityIdentifier: "project-workspace-choose",
                        canCreateDirectories: true,
                        onSelection: { applyProjectDirectory(url: $0) }
                    )
                    .disabled(project.isArchived)
                    if workspacePathInput.isEmpty == false && workspacePathInput.hasPrefix("/") == false {
                        Label("Enter an absolute path beginning with /.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(SuisuiTone.attention.color)
                            .accessibilityIdentifier("project-workspace-path-validation")
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: SuisuiSpacing.sm) {
                            applyProjectDirectoryButton
                            clearProjectDirectoryButton
                        }

                        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                            applyProjectDirectoryButton
                            clearProjectDirectoryButton
                        }
                    }
                }

                Section("Development Automation") {
                    ProjectDevelopmentAutomationPanel(
                        project: project,
                        viewModel: viewModel,
                        developmentTaskID: developmentTaskID,
                        onReviewDevelopmentAutomation: onReviewDevelopmentAutomation
                    )
                }
            }
        }
        .formStyle(.grouped)
    }

    private var receiptSnapshot: ExecutionReceiptHistorySnapshot {
        viewModel.executionReceiptHistorySnapshot(forProjectID: project.id)
    }

    private var statusText: String {
        if project.isArchived {
            return localizedDisplay("Archived")
        }
        return localizedDisplay(project.isCompleted ? "Completed" : "Active")
    }

    /// Explains the button below it instead of offering the same action twice.
    private var completionHint: String? {
        if project.isArchived {
            return localizedDisplay("Restore this project before editing tasks or including it in active summaries.")
        }
        guard !project.isCompleted,
              !project.tasks.isEmpty,
              project.tasks.allSatisfy({ $0.status == .done }) else {
            return nil
        }
        return localizedDisplay("All tasks are done. Complete the project to keep active views focused.")
    }

    private func refreshFields(from project: ProjectBoardProject) {
        title = project.title
        workspacePathInput = project.workspacePath ?? ""
    }

    private var applyProjectDirectoryButton: some View {
        Button {
            let path = workspacePathInput.trimmingCharacters(in: .whitespacesAndNewlines)
            applyProjectDirectory(url: URL(fileURLWithPath: path, isDirectory: true))
        } label: {
            Label("Apply Path", systemImage: "checkmark.circle")
        }
        .buttonStyle(.suisuiSecondary)
        .disabled(
            project.isArchived
                || workspacePathInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || workspacePathInput.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") == false
        )
        .help("Store the entered project directory and its local permission")
        .accessibilityIdentifier("project-workspace-apply-path")
        .accessibilityHint("Validates and stores the project directory entered in the path field.")
    }

    private var clearProjectDirectoryButton: some View {
        Button {
            if viewModel.clearProjectWorkspacePath(projectID: project.id) {
                workspacePathInput = ""
            }
        } label: {
            Label("Clear Directory", systemImage: "xmark.circle")
        }
        .buttonStyle(.suisuiSecondary)
        .disabled(project.isArchived || !project.hasWorkspaceDirectory)
        .help("Clear this project's local directory permission")
        .accessibilityIdentifier("project-workspace-clear")
        .accessibilityHint("Removes the stored project directory from Suisui without deleting files.")
    }

    private func applyProjectDirectory(url: URL) {
        #if canImport(AppKit)
        let standardizedURL = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardizedURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            viewModel.reportProjectWorkspaceSelectionFailure()
            return
        }
        let bookmarkData: Data
        do {
            // The bookmark keeps both typed and Finder-selected paths on the
            // same security-scoped persistence boundary used by automation.
            bookmarkData = try standardizedURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            viewModel.reportProjectWorkspaceSelectionFailure()
            return
        }
        if viewModel.assignProjectWorkspacePath(
            standardizedURL.path,
            bookmarkData: bookmarkData,
            projectID: project.id
        ) {
            workspacePathInput = standardizedURL.path
        }
        #endif
    }

    private func archiveSelectedProjectAfterConfirmationDismissal() {
        isConfirmingArchive = false
        DispatchQueue.main.async {
            viewModel.archiveSelectedProject()
        }
    }

    private func deleteSelectedProjectAfterConfirmationDismissal() {
        isConfirmingDelete = false
        DispatchQueue.main.async {
            viewModel.deleteSelectedProject()
        }
    }
}

private struct ProjectDevelopmentAutomationPanel: View {
    let project: ProjectBoardProject
    @ObservedObject var viewModel: ProjectBoardViewModel
    let developmentTaskID: Int64?
    let onReviewDevelopmentAutomation: (ActionPlan) -> Void

    @State private var pullRequestDraftKey: String?
    @State private var pullRequestBaseBranch = ""
    @State private var pullRequestTitle = ""
    @State private var pullRequestBody = ""
    @State private var commitDraftKey: String?
    @State private var commitRelativePaths = ""
    @State private var commitMessage = ""
    @State private var repositoryEditOperation: ProjectDevelopmentRepositoryEditOperation = .create
    @State private var repositoryEditRelativePath = ""
    @State private var repositoryEditExpectedSHA256 = ""
    @State private var repositoryEditContents = ""

    private var developmentTask: ProjectBoardTask? {
        guard let developmentTaskID else {
            return nil
        }
        return project.tasks.first { $0.id == developmentTaskID }
    }

    private var readiness: ProjectDevelopmentAutomationReadiness {
        viewModel.developmentAutomationReadiness(for: project, task: developmentTask)
    }

    private func repositoryRelativePath(for url: URL) -> String {
        guard let workspacePath = project.workspacePath else {
            return url.path
        }
        let workspaceURL = URL(fileURLWithPath: workspacePath, isDirectory: true).standardizedFileURL
        let selectedURL = url.standardizedFileURL
        let workspacePrefix = workspaceURL.path.hasSuffix("/") ? workspaceURL.path : "\(workspaceURL.path)/"
        guard selectedURL.path.hasPrefix(workspacePrefix) else {
            return selectedURL.path
        }
        return String(selectedURL.path.dropFirst(workspacePrefix.count))
    }

    private var developmentProgress: ProjectDevelopmentAutomationProgress {
        viewModel.developmentAutomationProgress(for: project, task: developmentTask)
    }

    private var pullRequestDraft: ProjectDevelopmentPullRequestCreationDraft? {
        viewModel.developmentPullRequestCreationDraft(for: project, task: developmentTask)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            Label(
                LocalizedStringKey(readiness.statusLabel),
                systemImage: readiness.isReady ? "checkmark.seal" : "exclamationmark.triangle"
            )
                .font(.headline)
                .foregroundStyle(readiness.isReady ? SuisuiTone.positive.color : SuisuiTone.attention.color)
                .accessibilityIdentifier("project-development-automation-status")

            if let blockingReason = readiness.blockingReason {
                Text(LocalizedStringKey(blockingReason))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let developmentTask {
                LabeledContent("Development Task", value: developmentTask.title)
                    .accessibilityIdentifier("project-development-automation-task")
            }

            if let branchNamePreview = readiness.branchNamePreview {
                LabeledContent("Branch Preview", value: branchNamePreview)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("project-development-automation-branch-preview")
            }

            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                Text("Pull request progress")
                    .font(.headline)

                if let nextApproval = developmentProgress.nextApproval {
                    VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                        Label(LocalizedStringKey(nextApproval.title), systemImage: "arrow.right.circle")
                            .font(.body)
                            .foregroundStyle(SuisuiBrand.soloBlue)
                        Text(LocalizedStringKey(nextApproval.detail))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("project-development-automation-next-approval")
                    .accessibilityHint("Shows the next receipt-backed approval to prevent pull requests from being left unreviewed.")
                }

                if let approvalPreview = developmentProgress.approvalPreview {
                    VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                        Label(LocalizedStringKey(approvalPreview.title), systemImage: "doc.text.magnifyingglass")
                            .font(.body)
                            .foregroundStyle(SuisuiBrand.soloBlue)

                        ForEach(approvalPreview.rows) { row in
                            LabeledContent(LocalizedStringKey(row.label), value: row.value)
                                .font(.callout)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("project-development-automation-approval-preview-row-\(row.id)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("project-development-automation-approval-preview")
                    .accessibilityHint("Shows the receipt-backed branch, commit, and pull request evidence for the next development approval.")
                }

                if let queueHandoff = developmentProgress.queueHandoff {
                    VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                        Label("Assistant Queue handoff", systemImage: "tray.full")
                            .font(.body)
                            .foregroundStyle(SuisuiBrand.soloBlue)

                        Text(verbatim: "\(queueHandoff.stateLabel) - \(queueHandoff.title)")
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(verbatim: queueHandoff.reviewReason)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let latestReceiptStatusLabel = queueHandoff.latestReceiptStatusLabel {
                            Text(verbatim: "\(String(localized: "Latest receipt")): \(latestReceiptStatusLabel)")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(queueHandoffStatusText(for: queueHandoff))
                            .font(.callout)
                            .foregroundStyle(queueHandoff.canRun ? SuisuiTone.positive.color : .secondary)

                        ForEach(Array(queueHandoff.capabilityLabels.enumerated()), id: \.offset) { index, capability in
                            Text(verbatim: localizedCapabilityLabel(capability))
                                .help(capability)
                                .font(.callout)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("project-development-automation-queue-handoff-capability-\(index)")
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("project-development-automation-queue-handoff")
                    .accessibilityHint("Shows the matching Assistant Queue item for the current development automation approval.")
                }

                ForEach(developmentProgress.stages) { stage in
                    HStack(alignment: .top, spacing: SuisuiSpacing.sm) {
                        Image(systemName: progressStageIcon(for: stage.status))
                            .foregroundStyle(progressStageColor(for: stage.status))
                            .frame(width: 16)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(LocalizedStringKey(stage.title))
                                    .font(.body)
                                Text(LocalizedStringKey(stage.status.label))
                                    .font(.callout)
                                    .foregroundStyle(progressStageColor(for: stage.status))
                            }
                            if let detail = stage.detail {
                                Text(verbatim: detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("project-development-automation-progress-stage-\(stage.id)")
                }

                if let pullRequestURL = developmentProgress.pullRequestURL {
                    LabeledContent("Pull Request", value: pullRequestURL)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("project-development-automation-progress-pr-url")
                }
                if let baseBranch = developmentProgress.baseBranch {
                    LabeledContent("Base Branch", value: baseBranch)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("project-development-automation-progress-base")
                }
                if let latestCommitOID = developmentProgress.latestCommitOID {
                    LabeledContent("Latest Commit", value: latestCommitOID)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("project-development-automation-progress-commit")
                }

                if let blockingReason = developmentProgress.blockingReason {
                    Text(LocalizedStringKey(blockingReason))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("project-development-automation-progress-message")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("project-development-automation-progress")

            if hasMatchingReviewPlan {
                Text(LocalizedStringKey("Review plan is ready. Approve and execute it before any local branch is created."))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-development-automation-review-ready")
            }

            // Each step unlocks on the receipt of the one before it, so only
            // the step that can run now is shown. When a step failed, nothing is
            // runnable and preparing the branch again is the way back.
            if !hasRunnableNextStep {
                Button {
                    guard let plan = viewModel.prepareDevelopmentAutomationReview(for: project, task: developmentTask) else {
                        return
                    }
                    onReviewDevelopmentAutomation(plan)
                } label: {
                    Label("Review branch automation", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.suisuiSecondary)
                .disabled(!readiness.isReady)
                .help("Opens an approval-gated review for preparing a local development branch.")
                .accessibilityIdentifier("project-development-automation-review")
                .accessibilityHint("Opens an approval-gated review for preparing a local development branch.")

                Button {
                    _ = viewModel.enqueueDevelopmentAutomationReview(for: project, task: developmentTask)
                } label: {
                    Label("Queue branch automation", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.suisuiSecondary)
                .disabled(!readiness.isReady)
                .help("Adds the development branch preparation plan to Assistant Queue without creating a branch.")
                .accessibilityIdentifier("project-development-automation-queue")
                .accessibilityHint("Adds the development branch preparation plan to Assistant Queue for review and approval.")
            }

            if developmentProgress.canQueueRepositoryEditReview {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Text("Repository edit review")
                        .font(.headline)

                    Picker("Repository edit operation", selection: $repositoryEditOperation) {
                        ForEach(ProjectDevelopmentRepositoryEditOperation.allCases) { operation in
                            Text(LocalizedStringKey(operation.title)).tag(operation)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("project-development-automation-edit-operation")

                    LocalPathSelectionField(
                        title: "Repository file path",
                        text: $repositoryEditRelativePath,
                        selectionKind: .file,
                        accessibilityIdentifier: "project-development-automation-edit-path",
                        baseDirectoryURL: project.workspacePath.map { URL(fileURLWithPath: $0, isDirectory: true) },
                        selectedPath: repositoryRelativePath(for:)
                    )

                    TextField("Expected SHA for updates", text: $repositoryEditExpectedSHA256)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-development-automation-edit-expected-sha")

                    TextEditor(text: $repositoryEditContents)
                        .font(.body)
                        .frame(minHeight: 96)
                        .scrollContentBackground(.hidden)
                        .padding(SuisuiSpacing.sm)
                        .background(SuisuiSurface.control, in: RoundedRectangle(cornerRadius: SuisuiRadius.control))
                        .accessibilityLabel("Repository file contents")
                        .accessibilityIdentifier("project-development-automation-edit-contents")

                    if let repositoryEditPreview {
                        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                            Label(LocalizedStringKey(repositoryEditPreview.title), systemImage: "doc.text.magnifyingglass")
                                .font(.body)
                                .foregroundStyle(.secondary)

                            ForEach(repositoryEditPreview.rows) { row in
                                LabeledContent(LocalizedStringKey(row.label), value: row.value)
                                    .font(.callout)
                                    .textSelection(.enabled)
                                    .accessibilityIdentifier("project-development-automation-edit-preview-row-\(row.id)")
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("project-development-automation-edit-preview")
                        .accessibilityHint("Shows the reviewed repository operation, path, branch, replacement summary, and content digest before queueing approval.")
                    }

                    Button {
                        _ = viewModel.enqueueDevelopmentRepositoryEditReview(
                            for: project,
                            task: developmentTask,
                            operation: repositoryEditOperation,
                            relativePath: repositoryEditRelativePath,
                            contents: repositoryEditContents,
                            expectedSHA256: repositoryEditExpectedSHA256
                        )
                    } label: {
                        Label("Queue repository edit review", systemImage: "doc.badge.gearshape")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .disabled(!canQueueRepositoryEditReview)
                    .help("Queues a scoped create or update file review after branch preparation evidence exists.")
                    .accessibilityIdentifier("project-development-automation-edit-queue")
                    .accessibilityHint("Adds the reviewed repository edit to Assistant Queue before verification.")
                }
            }

            if developmentProgress.canQueueVerificationReview {
                Button {
                    _ = viewModel.enqueueDevelopmentVerificationReview(for: project, task: developmentTask)
                } label: {
                    Label("Queue verification review", systemImage: "checkmark.shield")
                }
                .buttonStyle(.suisuiSecondary)
                .disabled(!developmentProgress.canQueueVerificationReview)
                .help("Queues an approved local verification command after branch preparation evidence exists.")
                .accessibilityIdentifier("project-development-automation-verification-queue")
                .accessibilityHint("Adds a local verification command to Assistant Queue before commit or push.")
            }

            if developmentProgress.canQueueCommitReview {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Text("Commit review")
                        .font(.headline)

                    TextField("Commit file paths", text: $commitRelativePaths)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-development-automation-commit-paths")

                    TextField("Commit message", text: $commitMessage)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-development-automation-commit-message")

                    Button {
                        _ = viewModel.enqueueDevelopmentCommitReview(
                            for: project,
                            task: developmentTask,
                            relativePathsText: commitRelativePaths,
                            commitMessage: commitMessage
                        )
                    } label: {
                        Label("Queue commit review", systemImage: "tray.and.arrow.down")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .disabled(!canQueueCommitReview)
                    .help("Queues a local commit review after verification evidence exists.")
                    .accessibilityIdentifier("project-development-automation-commit-queue")
                    .accessibilityHint("Adds the reviewed file list and commit message to Assistant Queue before push.")
                }
            }

            if developmentProgress.canQueueBranchPushReview {
                Button {
                    _ = viewModel.enqueueDevelopmentPushReview(for: project, task: developmentTask)
                } label: {
                    Label("Queue branch push review", systemImage: "arrow.up.circle")
                }
                .buttonStyle(.suisuiSecondary)
                .disabled(!developmentProgress.canQueueBranchPushReview)
                .help("Queues a branch push approval; execution rechecks the current branch, clean workspace, and GitHub origin before running.")
                .accessibilityIdentifier("project-development-automation-push-queue")
                .accessibilityHint("Adds only the branch push review to Assistant Queue; pull request creation still needs a separate approval.")
            }

            if developmentProgress.canQueuePullRequestCreationReview, pullRequestDraft != nil {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Text("Pull request creation")
                        .font(.headline)

                    TextField("Base branch", text: $pullRequestBaseBranch)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-development-automation-pr-base")

                    TextField("Pull request title", text: $pullRequestTitle)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-development-automation-pr-title")

                    TextEditor(text: $pullRequestBody)
                        .font(.body)
                        .frame(minHeight: 96)
                        .scrollContentBackground(.hidden)
                        .padding(SuisuiSpacing.sm)
                        .background(SuisuiSurface.control, in: RoundedRectangle(cornerRadius: SuisuiRadius.control))
                        .accessibilityLabel("Pull request body")
                        .accessibilityIdentifier("project-development-automation-pr-body")

                    Button {
                        _ = viewModel.enqueueDevelopmentPullRequestCreationReview(
                            for: project,
                            task: developmentTask,
                            baseBranch: pullRequestBaseBranch,
                            title: pullRequestTitle,
                            body: pullRequestBody
                        )
                    } label: {
                        Label("Queue pull request creation review", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .disabled(!canQueuePullRequestCreationReview)
                    .help("Queues GitHub pull request creation for approval after reviewing the base branch, title, and body.")
                    .accessibilityIdentifier("project-development-automation-pr-create-queue")
                    .accessibilityHint("Adds only the pull request creation review to Assistant Queue; review and merge still need separate approval.")
                }
            }

            if developmentProgress.canQueuePullRequestReviewGate {
                    Button {
                        _ = viewModel.enqueueDevelopmentPullRequestLifecycleReview(
                            for: project,
                            task: developmentTask,
                            operation: .reviewGate
                        )
                    } label: {
                        Label("Queue pull request review gate", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(.suisuiSecondary)
                .disabled(!developmentProgress.canQueuePullRequestReviewGate)
                    .help("Uses the pull request creation receipt to queue review, CI, unresolved thread, and mergeability checks.")
                    .accessibilityIdentifier("project-development-automation-pr-review-queue")
                    .accessibilityHint("Adds only the receipt-backed pull request review gate to Assistant Queue; merge still needs separate approval.")
            }

            if developmentProgress.canQueuePullRequestMergeGate {
                    Button {
                        _ = viewModel.enqueueDevelopmentPullRequestLifecycleReview(
                            for: project,
                            task: developmentTask,
                            operation: .merge
                        )
                    } label: {
                        Label("Queue pull request merge gate", systemImage: "arrow.triangle.merge")
                    }
                    .buttonStyle(.suisuiSecondary)
                .disabled(!developmentProgress.canQueuePullRequestMergeGate)
                    .help("Uses the review gate receipt to queue merge approval; execution rechecks the approved pull request before merging.")
                    .accessibilityIdentifier("project-development-automation-pr-merge-queue")
                    .accessibilityHint("Adds the receipt-backed merge gate to Assistant Queue after review evidence exists.")
            }

            DisclosureGroup("How This Works") {
                VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                    LabeledContent("Prepare Tool", value: readiness.toolName)
                        .textSelection(.enabled)

                    VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                        Text("Scoped file operations")
                            .font(.headline)

                        ForEach(readiness.allowedFileOperations, id: \.self) { operation in
                            Text(verbatim: operation)
                                .font(.callout.monospaced())
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(LocalizedStringKey(readiness.approvalBoundaryLabel))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("project-development-automation-approval-boundary")
                    }

                    VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                        Text("PR lifecycle tools")
                            .font(.headline)

                        ForEach(Array(readiness.lifecycleToolNames.enumerated()), id: \.offset) { index, toolName in
                            VStack(alignment: .leading, spacing: 2) {
                                Label(LocalizedStringKey(lifecycleToolDisplayName(for: toolName)), systemImage: lifecycleToolIcon(for: toolName))
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)

                                Text(toolName)
                                    .font(.callout)
                                    .foregroundStyle(.tertiary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("project-development-automation-lifecycle-tool-\(index)")
                        }
                    }

                    VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                        ForEach(Array(readiness.reviewSteps.enumerated()), id: \.offset) { index, step in
                            Label(LocalizedStringKey(step), systemImage: "checklist")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("project-development-automation-step-\(index)")
                        }
                    }
                }
                .padding(.top, SuisuiSpacing.sm)
            }
            .accessibilityIdentifier("project-development-automation-how")
        }
        .onAppear {
            syncCommitDraftIfNeeded()
            syncPullRequestDraftIfNeeded(pullRequestDraft)
        }
        .onChange(of: developmentTask?.id) { _, _ in
            syncCommitDraftIfNeeded()
        }
        .onChange(of: readiness.branchNamePreview) { _, _ in
            syncCommitDraftIfNeeded()
        }
        .onChange(of: pullRequestDraft) { _, newValue in
            syncPullRequestDraftIfNeeded(newValue)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-development-automation")
    }
    private var hasRunnableNextStep: Bool {
        developmentProgress.canQueueRepositoryEditReview
            || developmentProgress.canQueueVerificationReview
            || developmentProgress.canQueueCommitReview
            || developmentProgress.canQueueBranchPushReview
            || developmentProgress.canQueuePullRequestCreationReview
            || developmentProgress.canQueuePullRequestReviewGate
            || developmentProgress.canQueuePullRequestMergeGate
    }

    private var hasMatchingReviewPlan: Bool {
        guard let action = viewModel.developmentAutomationReviewPlan?.actions.first(where: { $0.tool == .developmentPreparePullRequestWorkflow }) else {
            return false
        }
        return action.arguments["projectId"] == .number(Double(project.id))
            && action.arguments["taskId"] == readiness.taskID.map { .number(Double($0)) }
            && action.arguments["branchName"] == readiness.branchNamePreview.map(JSONValue.string)
    }

    private var canQueuePullRequestCreationReview: Bool {
        developmentProgress.canQueuePullRequestCreationReview
            && !pullRequestBaseBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !pullRequestTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !pullRequestBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canQueueCommitReview: Bool {
        developmentProgress.canQueueCommitReview
            && !commitRelativePaths.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canQueueRepositoryEditReview: Bool {
        let hasRequiredUpdateDigest = repositoryEditOperation == .create
            || !repositoryEditExpectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return developmentProgress.canQueueRepositoryEditReview
            && !repositoryEditRelativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !repositoryEditContents.isEmpty
            && hasRequiredUpdateDigest
    }

    private var repositoryEditPreview: ProjectDevelopmentAutomationApprovalPreview? {
        viewModel.developmentRepositoryEditPreview(
            for: project,
            task: developmentTask,
            operation: repositoryEditOperation,
            relativePath: repositoryEditRelativePath,
            contents: repositoryEditContents,
            expectedSHA256: repositoryEditExpectedSHA256
        )
    }

    private func syncPullRequestDraftIfNeeded(_ draft: ProjectDevelopmentPullRequestCreationDraft?) {
        guard let draft else {
            return
        }
        let key = "\(draft.projectID):\(draft.taskID):\(draft.branchName)"
        guard pullRequestDraftKey != key else {
            return
        }
        pullRequestDraftKey = key
        pullRequestBaseBranch = draft.baseBranch
        pullRequestTitle = draft.title
        pullRequestBody = draft.body
    }

    private func syncCommitDraftIfNeeded() {
        guard let task = developmentTask,
              let branchName = readiness.branchNamePreview else {
            return
        }
        let key = "\(project.id):\(task.id):\(branchName)"
        guard commitDraftKey != key else {
            return
        }
        commitDraftKey = key
        commitRelativePaths = ""
        commitMessage = "Update task \(task.id)"
    }

    private func progressStageIcon(for status: ProjectDevelopmentAutomationProgressStageStatus) -> String {
        switch status {
        case .waiting:
            return "circle"
        case .ready:
            return "arrow.right.circle"
        case .succeeded:
            return "checkmark.circle"
        case .failed:
            return "xmark.octagon"
        }
    }

    private func progressStageColor(for status: ProjectDevelopmentAutomationProgressStageStatus) -> Color {
        switch status {
        case .waiting:
            return .secondary
        case .ready:
            return SuisuiBrand.soloBlue
        case .succeeded:
            return SuisuiTone.positive.color
        case .failed:
            return SuisuiTone.danger.color
        }
    }

    private func queueHandoffStatusText(
        for handoff: ProjectDevelopmentAutomationQueueHandoff
    ) -> LocalizedStringKey {
        switch handoff.state {
        case .approved:
            return handoff.canRun ? "Ready to run from Assistant Queue" : "Approved in Assistant Queue"
        case .running:
            return "Running in Assistant Queue"
        case .blocked:
            return "Blocked in Assistant Queue"
        case .failed:
            return "Failed in Assistant Queue"
        case .deferred:
            return "Deferred in Assistant Queue"
        case .done:
            return "Completed in Assistant Queue"
        case .rejected:
            return "Rejected in Assistant Queue"
        case .captured, .interpreted, .drafted, .waitingReview:
            return "Waiting for review approval"
        }
    }

    private func lifecycleToolIcon(for toolName: String) -> String {
        if toolName.contains("repository") {
            return "doc.text"
        }
        if toolName.contains("verification") {
            return "checkmark.shield"
        }
        if toolName.contains("commit") {
            return "tray.and.arrow.down"
        }
        if toolName.contains("push") || toolName.contains("pull_request") {
            return "arrow.up.right.circle"
        }
        if toolName.contains("merge") {
            return "arrow.triangle.merge"
        }
        return "point.topleft.down.curvedto.point.bottomright.up"
    }

    private func lifecycleToolDisplayName(for toolName: String) -> String {
        switch toolName {
        case ActionTool.developmentPreparePullRequestWorkflow.rawValue:
            return "Prepare branch"
        case ActionTool.developmentRepositoryListFiles.rawValue:
            return "List project files"
        case ActionTool.developmentRepositoryReadFile.rawValue:
            return "Read project file"
        case ActionTool.developmentRepositoryCreateFile.rawValue:
            return "Create project file"
        case ActionTool.developmentRepositoryUpdateFile.rawValue:
            return "Update project file"
        case ActionTool.developmentRunVerification.rawValue:
            return "Run verification"
        case ActionTool.developmentCommitChanges.rawValue:
            return "Commit changes"
        case ActionTool.developmentPushBranch.rawValue:
            return "Push branch"
        case ActionTool.developmentCreatePullRequest.rawValue:
            return "Create pull request"
        case ActionTool.developmentReviewPullRequestGate.rawValue:
            return "Review pull request"
        case ActionTool.developmentMergePullRequest.rawValue:
            return "Merge pull request"
        default:
            return "Development tool"
        }
    }
}

/// The single most useful next move for a project. Completing and restoring
/// have their own button, so they are never repeated here.
private enum ProjectInspectorSuggestion: Equatable {
    case createFirstTask
    case openTask(Int64, title: String)

    init?(project: ProjectBoardProject) {
        guard !project.isArchived, !project.isCompleted else {
            return nil
        }
        if project.taskCount == 0 {
            self = .createFirstTask
            return
        }
        let openTasks = project.tasks.filter { $0.status != .done }
        let nextTask = openTasks.first { $0.status == .blocked }
            ?? openTasks.first { $0.priority == .high }
            ?? openTasks
                .filter { $0.dueAt != nil }
                .min { ($0.dueAt ?? "") < ($1.dueAt ?? "") }
        guard let nextTask else {
            return nil
        }
        self = .openTask(nextTask.id, title: nextTask.title)
    }
}

private struct ProjectInspectorSuggestionSection: View {
    let project: ProjectBoardProject
    let suggestion: ProjectInspectorSuggestion
    @ObservedObject var viewModel: ProjectBoardViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text(suggestionText)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                applySuggestion()
            } label: {
                switch suggestion {
                case .createFirstTask:
                    Label("Add the First Task", systemImage: "plus")
                case .openTask:
                    Label("Open Task", systemImage: "arrow.right")
                }
            }
            .buttonStyle(.suisuiSecondary)
            .keyboardShortcut(.return, modifiers: [.command])
            .help("Applies the local next-step suggestion to the selected project")
            .accessibilityIdentifier("project-inspector-apply-suggestion")
            .accessibilityHint("Applies the local next-step suggestion to the selected project.")
        }
    }

    private var suggestionText: String {
        switch suggestion {
        case .createFirstTask:
            return localizedDisplay("Create a first concrete task so the project has a next action.")
        case .openTask(_, let title):
            return title
        }
    }

    private func applySuggestion() {
        switch suggestion {
        case .createFirstTask:
            _ = viewModel.createTask(title: localizedDisplay("Define next action"), projectID: project.id, status: .backlog)
        case .openTask(let taskID, _):
            viewModel.selectedTaskID = taskID
        }
    }
}

struct TaskInspectorView: View {
    let task: ProjectBoardTask
    @ObservedObject var viewModel: ProjectBoardViewModel
    let onClose: () -> Void

    @State private var title: String
    @State private var detail: String
    @State private var status: ProjectTaskStatus
    @State private var priority: ProjectTaskPriority
    @State private var dueDate: TaskDueDateFieldState
    @State private var hasInvalidPersistedDueDate: Bool
    @State private var recurrence: String
    @State private var isConfirmingDelete = false

    init(task: ProjectBoardTask, viewModel: ProjectBoardViewModel, onClose: @escaping () -> Void) {
        self.task = task
        self.viewModel = viewModel
        self.onClose = onClose
        _title = State(initialValue: task.title)
        _detail = State(initialValue: task.detail)
        _status = State(initialValue: task.status)
        _priority = State(initialValue: task.priority)
        let parsedDueDate = TaskDueDateFieldState.parsePersisted(task.dueAt)
        _dueDate = State(initialValue: parsedDueDate.state)
        _hasInvalidPersistedDueDate = State(initialValue: parsedDueDate.isInvalid)
        _recurrence = State(initialValue: task.recurrence ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            InspectorCloseHeader(
                title: "Task Details",
                closeTitle: "Close Task Details",
                closeHelp: String(localized: "Close Task Details"),
                closeAccessibilityIdentifier: "task-inspector-close",
                onClose: onClose
            )

            if let failure = viewModel.taskSaveFailure(taskID: task.id) {
                HStack(spacing: SuisuiSpacing.sm) {
                    Label(localizedSettingsDisplay(failure.message), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(SuisuiTone.danger.color)
                        .accessibilityIdentifier("task-inspector-save-error")
                    Spacer(minLength: 8)
                    Button("Retry", systemImage: "arrow.clockwise") {
                        viewModel.retryCurrentFailure()
                    }
                    .buttonStyle(.suisuiSecondary)
                    .controlSize(.small)
                    .accessibilityIdentifier("task-inspector-save-retry")
                    .accessibilityHint("Retries saving the current task edits.")
                }
                .padding(.horizontal, SuisuiSpacing.lg)
                .padding(.bottom, SuisuiSpacing.sm)
            }

            Form {
                Section {
                    TextField("Title", text: $title)
                        .accessibilityIdentifier("task-inspector-title")
                    TextField("Detail", text: $detail, axis: .vertical)
                        .lineLimit(4...8)
                        .accessibilityIdentifier("task-inspector-detail")
                }

                Section {
                    Picker("Status", selection: $status) {
                        ForEach(ProjectTaskStatus.allCases) { status in
                            Label {
                                Text(LocalizedStringKey(status.title))
                            } icon: {
                                Image(systemName: status.systemImage)
                            }
                            .tag(status)
                        }
                    }
                    .accessibilityIdentifier("task-inspector-status")

                    Picker("Priority", selection: $priority) {
                        ForEach(ProjectTaskPriority.allCases) { priority in
                            Text(LocalizedStringKey(priority.label))
                                .tag(priority)
                        }
                    }
                    .accessibilityIdentifier("task-inspector-priority")

                    if let persistedDate = dueDate.persistedDate {
                        DatePicker(
                            "Due",
                            selection: Binding(
                                get: { persistedDate },
                                set: {
                                    dueDate = .value($0)
                                    hasInvalidPersistedDueDate = false
                                }
                            ),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .accessibilityIdentifier("task-inspector-due")

                        Button("Clear Due Date", systemImage: "xmark.circle") {
                            dueDate = .empty
                            hasInvalidPersistedDueDate = false
                        }
                        .buttonStyle(.suisuiSecondary)
                        .controlSize(.small)
                        .accessibilityIdentifier("task-inspector-due-clear")
                        .accessibilityHint("Removes the due date after Save Changes is pressed.")
                    } else {
                        Button("Set Due Date", systemImage: "calendar.badge.plus") {
                            dueDate = .value(Date())
                            hasInvalidPersistedDueDate = false
                        }
                        .buttonStyle(.suisuiSecondary)
                        .controlSize(.small)
                        .accessibilityIdentifier("task-inspector-due")
                        .accessibilityHint(
                            "Adds a due date that can be adjusted with the native date picker.")
                    }

                    if hasInvalidPersistedDueDate {
                        Label(
                            "The saved due date is invalid. Set or clear it before saving.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(SuisuiTone.attention.color)
                        .accessibilityIdentifier("task-inspector-due-error")
                    }

                    Picker("Repeat", selection: $recurrence) {
                        Text("None").tag("")
                        Text("Daily").tag("daily")
                        Text("Weekly").tag("weekly")
                        Text("Monthly").tag("monthly")
                    }
                    .help("Repeats the task by creating the next occurrence when it is completed")
                    .accessibilityIdentifier("task-inspector-recurrence-picker")
                    LabeledContent("Project", value: viewModel.projectTitle(for: task))
                }

                if let targetStatus = TaskInspectorSuggestionSection.targetStatus(for: task) {
                    Section("Suggestion") {
                        TaskInspectorSuggestionSection(
                            task: task,
                            targetStatus: targetStatus,
                            viewModel: viewModel
                        )
                    }
                }

                if viewModel.supportsTaskReview {
                    Section(reviewLabel("Review order")) {
                        TaskDecisionCard(task: task, viewModel: viewModel, editable: task.status != .done &&
                            task.status != .blocked && viewModel.selectedProject?.status == "active")
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("task-review-card")
                    }
                }

                Section("Ask the Assistant") {
                    TaskInspectorAutomationSection(task: task, viewModel: viewModel)
                }

                if receiptSnapshot.hasVisibleContent {
                    Section("Task AI Activity") {
                        ExecutionReceiptHistoryInspectorSection(
                            snapshot: receiptSnapshot,
                            accessibilityIdentifier: "task-execution-receipts"
                        )
                    }
                }

                Section {
                    if isConfirmingDelete {
                        InspectorDestructiveConfirmation(
                            title: "Delete this task?",
                            message: "This removes the task from the local Suisui database.",
                            confirmTitle: "Delete Task",
                            confirmSystemImage: "trash",
                            // The runtime AX preflight tracks this generated cancel
                            // identifier after opening the destructive confirmation:
                            // task-inspector-delete-confirmation-cancel.
                            accessibilityIdentifier: "task-inspector-delete-confirmation",
                            confirmAction: deleteSelectedTaskAfterConfirmationDismissal,
                            cancelAction: { isConfirmingDelete = false }
                        )
                    } else {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("Delete Task", systemImage: "trash")
                        }
                        .buttonStyle(.suisuiSecondary)
                        .keyboardShortcut(.delete, modifiers: [.command])
                        .help("Deletes the selected task after confirmation")
                        .accessibilityIdentifier("task-inspector-delete")
                        .accessibilityHint("Deletes the selected task after confirmation.")
                    }
                }
            }
            .formStyle(.grouped)
            .accessibilityIdentifier("task-inspector")
            .accessibilityLabel("Task inspector for \(task.title)")
            .accessibilityHint("Edit, save, move, or delete the selected task.")

            InspectorSaveBar {
                Button {
                    saveChanges()
                } label: {
                    Label("Save Changes", systemImage: "checkmark.circle")
                }
                .buttonStyle(.suisuiPrimary)
                .disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || hasInvalidPersistedDueDate
                        || !hasUnsavedChanges
                )
                .keyboardShortcut("s", modifiers: [.command])
                .help("Saves edits to the selected task in the local Suisui database")
                .accessibilityIdentifier("task-inspector-save")
                .accessibilityHint(
                    "Saves edits to the selected task in the local Suisui database.")
            }
        }
        .onAppear {
            refreshFields(from: task)
        }
        .onChange(of: task) { _, newTask in
            refreshFields(from: newTask)
        }
    }

    private var receiptSnapshot: ExecutionReceiptHistorySnapshot {
        viewModel.executionReceiptHistorySnapshot(forTaskID: task.id)
    }

    private var hasUnsavedChanges: Bool {
        title != task.title
            || detail != task.detail
            || status != task.status
            || priority != task.priority
            || dueDate != TaskDueDateFieldState.parsePersisted(task.dueAt).state
            || TaskDueDateFieldState.parsePersisted(task.dueAt).isInvalid
            || recurrence != (task.recurrence ?? "")
    }

    private func refreshFields(from task: ProjectBoardTask) {
        title = task.title
        detail = task.detail
        status = task.status
        priority = task.priority
        let parsedDueDate = TaskDueDateFieldState.parsePersisted(task.dueAt)
        dueDate = parsedDueDate.state
        hasInvalidPersistedDueDate = parsedDueDate.isInvalid
        recurrence = task.recurrence ?? ""
    }

    private func saveChanges() {
        guard !hasInvalidPersistedDueDate else { return }
        viewModel.updateSelectedTask(
            title: title,
            detail: detail,
            status: status,
            priority: priority,
            dueDate: dueDate.persistedDate,
            recurrence: recurrence.nilIfBlank
        )
    }

    private func deleteSelectedTaskAfterConfirmationDismissal() {
        isConfirmingDelete = false
        DispatchQueue.main.async {
            viewModel.deleteSelectedTask()
        }
    }
}

private struct InspectorDestructiveConfirmation: View {
    let title: String
    let message: String
    let confirmTitle: String
    let confirmSystemImage: String
    let accessibilityIdentifier: String
    let confirmAction: () -> Void
    let cancelAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label(localizedDisplay(title), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(SuisuiTone.danger.color)
            Text(localizedDisplay(message))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: SuisuiSpacing.sm) {
                Button("Cancel", role: .cancel, action: cancelAction)
                    .buttonStyle(.suisuiSecondary)
                    .accessibilityIdentifier("\(accessibilityIdentifier)-cancel")
                    .accessibilityLabel(localizedDisplay("Cancel \(confirmTitle)"))
                    .accessibilityHint("Closes this confirmation and changes nothing.")
                Button(role: .destructive, action: confirmAction) {
                    Label(localizedDisplay(confirmTitle), systemImage: confirmSystemImage)
                }
                .buttonStyle(.suisuiPrimary)
                .accessibilityIdentifier("\(accessibilityIdentifier)-confirm")
                .accessibilityLabel(localizedDisplay("Confirm \(confirmTitle)"))
                .accessibilityHint(localizedDisplay(message))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private extension ExecutionReceiptHistorySnapshot {
    /// An empty history says nothing useful in a panel, but a history that
    /// failed to load must still be reported.
    var hasVisibleContent: Bool {
        unavailableMessage != nil || !rows.isEmpty
    }
}

private struct ExecutionReceiptHistoryInspectorSection: View {
    let snapshot: ExecutionReceiptHistorySnapshot
    let accessibilityIdentifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if let unavailableMessage = snapshot.unavailableMessage {
                Label("AI activity is unavailable", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(SuisuiTone.attention.color)
                Text(unavailableMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(snapshot.rows) { row in
                    ExecutionReceiptHistoryRowView(row: row)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private struct TaskInspectorSuggestionSection: View {
    let task: ProjectBoardTask
    let targetStatus: ProjectTaskStatus
    @ObservedObject var viewModel: ProjectBoardViewModel

    static func targetStatus(for task: ProjectBoardTask) -> ProjectTaskStatus? {
        task.status == .blocked ? .inProgress : task.status.nextStatus
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if task.status == .blocked {
                Text("If the blocker is resolved, move this task back into active work.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                viewModel.moveSelectedTask(to: targetStatus)
            } label: {
                Label(
                    localizedDisplay("Move to %@", localizedDisplay(targetStatus.title)),
                    systemImage: targetStatus.systemImage
                )
            }
            .buttonStyle(.suisuiSecondary)
            .keyboardShortcut(.return, modifiers: [.command])
            .help("Applies the local next-step suggestion to the selected task")
            .accessibilityIdentifier("task-inspector-apply-suggestion")
            .accessibilityHint("Applies the local next-step suggestion to the selected task.")
        }
    }
}

private struct TaskInspectorAutomationSection: View {
    let task: ProjectBoardTask
    @ObservedObject var viewModel: ProjectBoardViewModel

    private var hasReviewDraft: Bool {
        viewModel.taskAutomationReviewDecision?.selectedTasks.contains(where: { $0.id == task.id }) == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            if hasReviewDraft {
                Text("Review draft is ready. Running it only starts local task execution.")
                    .fixedSize(horizontal: false, vertical: true)

                if !documentDeliverableReviews.isEmpty {
                    documentDeliverableReviewView(documentDeliverableReviews)
                }

                Button {
                    viewModel.runApprovedAutomationForSelectedTask()
                } label: {
                    Label("Run approved plan", systemImage: "play.circle")
                }
                .buttonStyle(.suisuiSecondary)
                .help("Runs the reviewed local task step after explicit user approval")
                .accessibilityIdentifier("task-auto-execution-run-plan")
                .accessibilityHint("Runs the reviewed local task step after explicit user approval.")
            } else {
                Text("Review-only task automation")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    viewModel.prepareAutomationReviewForSelectedTask()
                } label: {
                    Label("Review automation plan", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.suisuiSecondary)
                .help("Prepares review-only local automation for the selected task")
                .accessibilityIdentifier("task-auto-execution-review")
                .accessibilityHint("Prepares review-only local automation for the selected task.")
            }

            if let receipt = latestApprovedExecutionReceipt {
                approvedExecutionReceiptView(receipt)
            }
        }
    }

    private var documentDeliverableReviews: [TaskAutomationDocumentDeliverableReview] {
        viewModel.taskAutomationDocumentDeliverableReviews
    }

    private var latestApprovedExecutionReceipt: ApprovedAutomationExecutionReceipt? {
        // Show the persisted redacted receipt, not current task text, so the audit trail
        // stays tied to what the user approved.
        viewModel.approvedAutomationExecutionReceipts.last { $0.taskID == task.id }
    }

    private func documentDeliverableReviewView(_ reviews: [TaskAutomationDocumentDeliverableReview]) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("Document deliverables", systemImage: "doc.text.magnifyingglass")
                .font(.body.weight(.semibold))

            ForEach(reviews) { deliverable in
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Text(deliverable.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)

                    HStack(spacing: SuisuiSpacing.sm) {
                        Text(localizedDisplay(deliverable.riskLevel.rawValue.capitalized))
                        Text(deliverable.suggestedPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)

                    Text(deliverable.rationale)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)

                    if !deliverable.sourceDocuments.isEmpty {
                        Text("Source documents")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(deliverable.sourceDocuments) { source in
                            documentSourceRow(source)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-auto-execution-document-deliverables")
        .accessibilityLabel("Document deliverables")
        .accessibilityHint("Shows the draft-only document outputs and redacted source documents for the reviewed automation plan.")
    }

    private func documentSourceRow(_ source: TaskAutomationDocumentSourceReview) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            Text(source.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
            Text(source.redactedSummary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            Text(source.inclusionReason)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.leading, SuisuiSpacing.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("task-auto-execution-document-source-\(source.id)")
        .accessibilityLabel("Automation document source")
        .accessibilityValue(documentSourceAccessibilityValue(source))
        .accessibilityHint("Shows the redacted document source preview used for the reviewed automation draft.")
    }

    private func documentSourceAccessibilityValue(_ source: TaskAutomationDocumentSourceReview) -> String {
        [
            localizedDisplay("Title: %@", source.title),
            localizedDisplay("Summary: %@", source.redactedSummary),
            localizedDisplay("Reason: %@", source.inclusionReason)
        ].joined(separator: ", ")
    }

    private func approvedExecutionReceiptView(_ receipt: ApprovedAutomationExecutionReceipt) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("Approved execution receipt", systemImage: "checkmark.seal")
                .font(.body.weight(.semibold))

            Text("Task: \(receipt.redactedTaskTitle)")
                .lineLimit(2)
            Text("Reviewed detail: \(receipt.redactedTaskDetail)")
                .lineLimit(3)
            Text(statusChangeText(receipt))
            Text("Reason: \(receipt.reviewReason)")
                .lineLimit(2)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("approved-execution-receipt")
        .accessibilityLabel("Approved execution receipt")
        .accessibilityValue(approvedExecutionReceiptAccessibilityValue(receipt))
        .accessibilityHint("Shows the redacted task title and detail that were approved and executed.")
    }

    private func statusChangeText(_ receipt: ApprovedAutomationExecutionReceipt) -> String {
        localizedDisplay(
            "Status: %@ to %@",
            localizedDisplay(receipt.statusBefore.title),
            localizedDisplay(receipt.statusAfter.title)
        )
    }

    private func approvedExecutionReceiptAccessibilityValue(_ receipt: ApprovedAutomationExecutionReceipt) -> String {
        [
            localizedDisplay("Task: %@", receipt.redactedTaskTitle),
            localizedDisplay("Reviewed detail: %@", receipt.redactedTaskDetail),
            statusChangeText(receipt),
            localizedDisplay("Reason: %@", receipt.reviewReason)
        ].joined(separator: ", ")
    }
}
