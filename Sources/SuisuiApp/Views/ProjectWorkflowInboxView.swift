import Foundation
import SuisuiCore
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

/// The reference filters are view-local, so selection must be reconciled
/// against the IDs rendered by this view rather than the ViewModel's filter.
func inboxVisibleSelectionID(current: Int64?, visibleTaskIDs: [Int64]) -> Int64? {
    guard let current, visibleTaskIDs.contains(current) else {
        return visibleTaskIDs.first
    }
    return current
}

struct InboxWorkflowView: View {
    @ObservedObject var viewModel: ProjectBoardViewModel
    var selectInboxTask: (ProjectBoardTask) -> Void = { _ in }
    @State private var voiceMemoDraft = ""
    @State private var voiceMemoCaptureID: Int64?
    // Sorting stays view-local so reviewing the same Inbox from another window
    // does not rewrite the shared capture order or persistence model.
    @State private var sortOrder: InboxSortOrder = .newest
    @State private var referenceFilter: InboxReferenceFilter = .all
    @State private var showUnprocessedOnly = true
    @State private var lastReviewRefreshMinute: Date?
    @Environment(\.cockpitAuthoritativeContentWidth) private var authoritativeContentWidth

    private var tasks: [ProjectBoardTask] {
        let referenceTasks = viewModel.inboxReferenceTasks(
            for: referenceFilter,
            unprocessedOnly: showUnprocessedOnly
        )
        switch sortOrder {
        case .newest:
            return sortByCaptureDate(referenceTasks, descending: true)
        case .oldest:
            return sortByCaptureDate(referenceTasks, descending: false)
        case .title:
            return sortByTitle(referenceTasks)
        }
    }

    private func sortByTitle(_ tasks: [ProjectBoardTask]) -> [ProjectBoardTask] {
        // Localized comparison can tie for equivalent titles; the ID tie-break
        // keeps the row order stable across SwiftUI redraws and reloads.
        tasks.sorted { lhs, rhs in
            let comparison = lhs.title.localizedStandardCompare(rhs.title)
            return comparison == .orderedAscending
                || (comparison == .orderedSame && lhs.id < rhs.id)
        }
    }

    private func sortByCaptureDate(
        _ tasks: [ProjectBoardTask],
        descending: Bool
    ) -> [ProjectBoardTask] {
        tasks.sorted { lhs, rhs in
            let lhsDate = captureDate(for: lhs)
            let rhsDate = captureDate(for: rhs)
            switch (lhsDate, rhsDate) {
            case let (lhsDate?, rhsDate?):
                if lhsDate != rhsDate {
                    return descending ? lhsDate > rhsDate : lhsDate < rhsDate
                }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                break
            }
            return descending ? lhs.id > rhs.id : lhs.id < rhs.id
        }
    }

    private func captureDate(for task: ProjectBoardTask) -> Date? {
        task.createdAt.flatMap { SuisuiTimestampDisplay.parse($0)?.date }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            GeometryReader { proxy in
                let layoutWidth = CockpitSplitLayout.layoutWidth(measuredWidth: proxy.size.width, authoritativeContentWidth: authoritativeContentWidth)
                let isWide = CockpitSplitLayout.presentsSplitRail(
                    measuredWidth: proxy.size.width,
                    authoritativeContentWidth: authoritativeContentWidth
                )
                let railWidth = CGFloat(CockpitLayoutPolicy.railWidth)
                Group {
                    if isWide {
                        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                            inboxHeader
                            HStack(alignment: .top, spacing: SuisuiSpacing.lg) {
                                ScrollView {
                                    inboxTaskList(opensActionsInPlace: false)
                                        .padding(.bottom, SuisuiSpacing.sm)
                                }
                                .cockpitSplitPrimaryColumn()
                                triageRail(fillsAvailableHeight: true)
                                    .cockpitSplitSecondaryRail(width: railWidth)
                                    .frame(maxHeight: .infinity, alignment: .topLeading)
                            }
                            // Take the height left under the header; sizing from the full
                            // proxy pushes the rail's bottom edge past the window.
                            .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                        }
                        .padding(.top, SuisuiSpacing.xl)
                        .cockpitSplitRow(maxWidth: layoutWidth)
                        .suisuiPageColumn(spansRail: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        // Distinct identities prevent SwiftUI from reusing AppKit-backed
                        // frames when a live resize moves the triage rail across columns.
                        .id("inbox-wide-workflow")
                    } else {
                        ScrollView(.vertical) {
                            VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                                inboxHeader
                                inboxTaskList(opensActionsInPlace: true)
                            }
                            .padding(.vertical, SuisuiSpacing.xl)
                            .suisuiPageColumn()
                        }
                        .defaultScrollAnchor(.top)
                        .id("inbox-compact-workflow")
                        .accessibilityIdentifier("inbox-compact-workflow-scroll")
                    }
                }
            }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-workflow")
            .onAppear {
                refreshInboxReviewAvailability(at: timeline.date)
                synchronizeSelection(with: tasks.map(\.id))
            }
            .onChange(of: timeline.date) { _, date in
                refreshInboxReviewAvailability(at: date)
            }
            .onChange(of: tasks.map(\.id)) { _, visibleTaskIDs in
                synchronizeSelection(with: visibleTaskIDs)
            }
            .onChange(of: viewModel.selectedTaskID) { _, _ in
                synchronizeSelection(with: tasks.map(\.id))
                // Hydrate from the newly selected capture so this parent observer
                // and the child capture observer converge regardless of call order.
                let capture = viewModel.selectedInboxCaptureRecords.first
                voiceMemoCaptureID = capture?.id
                voiceMemoDraft = capture?.memo ?? ""
            }
        }
    }

    private func refreshInboxReviewAvailability(at date: Date) {
        let minute = Calendar.autoupdatingCurrent.dateInterval(of: .minute, for: date)?.start ?? date
        guard lastReviewRefreshMinute != minute else {
            return
        }
        lastReviewRefreshMinute = minute
        viewModel.refreshInboxReviewAvailability(at: date)
    }

    private func synchronizeSelection(with visibleTaskIDs: [Int64]) {
        if ProjectBoardTaskSelectionPersistence.environmentSuppressesInboxAutoSelection,
           ProjectBoardTaskSelectionPersistence.environmentOverrideTaskID == nil {
            if viewModel.selectedTaskID != nil {
                viewModel.selectedTaskID = nil
            }
            return
        }
        let visibleSelectionID = inboxVisibleSelectionID(
            current: viewModel.selectedTaskID,
            visibleTaskIDs: visibleTaskIDs
        )
        guard visibleSelectionID != viewModel.selectedTaskID else {
            return
        }
        viewModel.selectedTaskID = visibleSelectionID
    }

    private var inboxHeader: some View {
        InboxReferenceHeader(
            sortOrder: $sortOrder,
            viewModel: viewModel,
            referenceFilter: $referenceFilter,
            showUnprocessedOnly: $showUnprocessedOnly
        )
    }

    private func inboxTaskList(opensActionsInPlace: Bool) -> some View {
        InboxTaskList(
            tasks: tasks,
            viewModel: viewModel,
            referenceDate: Date(),
            onSelectTask: selectInboxTask
        ) {
            if opensActionsInPlace {
                triageRail(fillsAvailableHeight: false)
            }
        }
    }

    private func triageRail(fillsAvailableHeight: Bool) -> some View {
        InboxTriageRail(
            task: viewModel.selectedTask,
            viewModel: viewModel,
            memoDraft: $voiceMemoDraft,
            memoCaptureID: $voiceMemoCaptureID,
            voiceDetailAccessibilityIdentifier: "inbox-voice-intake-detail",
            fillsAvailableHeight: fillsAvailableHeight
        )
    }
}

private enum InboxSortOrder: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case title

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .newest:
            "Newest First"
        case .oldest:
            "Oldest First"
        case .title:
            "Title"
        }
    }
}

private struct InboxReferenceHeader: View {
    @Binding var sortOrder: InboxSortOrder
    @ObservedObject var viewModel: ProjectBoardViewModel
    @Binding var referenceFilter: InboxReferenceFilter
    @Binding var showUnprocessedOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            SuisuiScreenHeader(
                "Inbox",
                subtitle: localizedDisplay("Choose what to do with each item.")
            ) {
                displayOptionsMenu
            }

            HStack(spacing: SuisuiSpacing.sm) {
                ForEach(InboxReferenceFilter.allCases) { filter in
                    filterButton(filter)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("inbox-triage-filter")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-reference-header")
    }

    @ViewBuilder
    private func filterButton(_ filter: InboxReferenceFilter) -> some View {
        let isSelected = referenceFilter == filter
        let button = Button(filterTitle(filter)) { referenceFilter = filter }
            .controlSize(.small)
            .accessibilityLabel(filterAccessibilityLabel(filter))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        if isSelected {
            button.buttonStyle(.suisuiPrimary)
        } else {
            button.buttonStyle(.suisuiSecondary)
        }
    }

    private var displayOptionsMenu: some View {
        Menu("Display Options", systemImage: "line.3.horizontal.decrease.circle") {
            Picker("Sort", selection: $sortOrder) {
                ForEach(InboxSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Unprocessed only", isOn: $showUnprocessedOnly)
            Toggle("Show Done", isOn: Binding(
                get: { viewModel.showsCompletedWorkflowTasks },
                set: { viewModel.setShowsCompletedWorkflowTasks($0) }
            ))
        }
        .fixedSize()
        .help("Sort and filter the Inbox")
        .accessibilityLabel("Display Options")
        .accessibilityIdentifier("inbox-display-options")
    }

    /// The tab counts what the list below it shows.
    private func inboxCount(for filter: InboxReferenceFilter) -> Int {
        viewModel.inboxReferenceCount(for: filter, unprocessedOnly: showUnprocessedOnly)
    }

    private func filterTitle(_ filter: InboxReferenceFilter) -> String {
        "\(String(localized: String.LocalizationValue(filter.title))) (\(inboxCount(for: filter)))"
    }

    private func filterAccessibilityLabel(_ filter: InboxReferenceFilter) -> String {
        "\(String(localized: String.LocalizationValue(filter.title))), \(inboxCount(for: filter))"
    }
}

/// One item per card. On a single column the chosen card opens its choices
/// right below the title, so the eye never has to travel to another panel.
private struct InboxTaskList<Actions: View>: View {
    let tasks: [ProjectBoardTask]
    @ObservedObject var viewModel: ProjectBoardViewModel
    let referenceDate: Date
    let onSelectTask: (ProjectBoardTask) -> Void
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if tasks.isEmpty {
                ContentUnavailableView(
                    "Inbox is clear",
                    systemImage: "tray",
                    description: Text("Write or say anything you remember. It waits here until you decide what to do.")
                )
                .frame(maxWidth: .infinity, minHeight: 260)
            } else {
                ForEach(tasks) { task in
                    let isSelected = viewModel.selectedTaskID == task.id
                    VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                        InboxTaskRow(
                            task: task,
                            summary: viewModel.inboxTriageSummary(for: task),
                            category: viewModel.inboxReferenceCategory(for: task),
                            triageRecord: viewModel.inboxTriageRecord(for: task),
                            referenceDate: referenceDate,
                            projectTitle: viewModel.projectTitle(for: task),
                            isSelected: isSelected,
                            onSelect: { onSelectTask(task) }
                        )
                        if isSelected {
                            actions
                        }
                    }
                    .soloCard()
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
                                .strokeBorder(SuisuiBrand.soloBlue, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-reference-task-list")
    }
}

private struct InboxTaskRow: View {
    let task: ProjectBoardTask
    let summary: InboxTriageSummary
    let category: InboxReferenceCategory
    let triageRecord: InboxTriageRecord?
    let referenceDate: Date
    let projectTitle: String
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: SuisuiSpacing.md) {
                Image(systemName: task.status == .done ? "checkmark.circle.fill" : symbol)
                    .font(.title3)
                    .foregroundStyle(task.status == .done ? SuisuiTone.positive.color : SuisuiBrand.soloBlue)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(SuisuiTypography.body.weight(.medium))
                        .lineLimit(isSelected ? 4 : 2)
                        .help(task.title)
                    Text(metadata)
                        .font(SuisuiTypography.metadata)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("inbox-row-triage-summary-\(task.id)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Open task \(task.title)")
        .accessibilityValue(
            "\(summary.accessibilityValue), \(triageAccessibilityValue), Project: \(projectTitle)"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("workflow-task-row-\(task.id)")
    }

    private var metadata: String {
        let source = localizedDisplay(summary.sourceLabel)
        guard let due = task.todayDueDisplayLabel() else { return source }
        return "\(source) · \(due)"
    }

    private var triageAccessibilityValue: String {
        InboxTriageStatePresentation.label(for: triageRecord, referenceDate: referenceDate)
    }

    private var symbol: String {
        switch category {
        case .task: "circle"
        case .proposal: "sparkles"
        case .notification: "bell"
        }
    }
}

private enum InboxTriageStatePresentation {
    static func label(for record: InboxTriageRecord?, referenceDate: Date) -> String {
        switch record?.disposition {
        case .task:
            return String(localized: "Processed task")
        case .scheduled:
            return String(localized: "Inbox scheduled")
        case .project:
            return String(localized: "Inbox project")
        case .reviewLater:
            guard let rawReviewAt = record?.reviewAt,
                  let parsed = SuisuiTimestampDisplay.parse(rawReviewAt) else {
                return String(localized: "Review due")
            }
            let display = SuisuiTimestampDisplay.absolute(parsed, calendar: .autoupdatingCurrent)
            if parsed.date <= referenceDate {
                return String(localized: "Review due")
            }
            return String(format: String(localized: "Review tomorrow at %@"), display)
        case .unprocessed, nil:
            return String(localized: "Unprocessed")
        }
    }
}

private struct InboxTriageRail: View {
    let task: ProjectBoardTask?
    @ObservedObject var viewModel: ProjectBoardViewModel
    @Binding var memoDraft: String
    @Binding var memoCaptureID: Int64?
    let voiceDetailAccessibilityIdentifier: String
    let fillsAvailableHeight: Bool

    var body: some View {
        VStack(spacing: 0) {
            if fillsAvailableHeight {
                ScrollView {
                    actionPanel.soloCard()
                }
                .accessibilityIdentifier("inbox-reference-detail")
            } else {
                actionPanel
            }
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: fillsAvailableHeight ? .infinity : nil,
            alignment: .topLeading
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(fillsAvailableHeight ? "inbox-triage-rail" : "inbox-action-panel")
            .accessibilityLabel(fillsAvailableHeight ? "Inbox triage station" : "Inbox classification actions")
            .accessibilityHint("Keeps selected Inbox item review and classification actions visible without opening the task inspector.")
    }

    private var actionPanel: some View {
        InboxActionPanel(
            task: task,
            viewModel: viewModel,
            memoDraft: $memoDraft,
            memoCaptureID: $memoCaptureID,
            voiceDetailAccessibilityIdentifier: voiceDetailAccessibilityIdentifier,
            accessibilityIdentifier: fillsAvailableHeight ? "inbox-action-panel" : "inbox-action-panel-content",
            // The open card already carries the title right above.
            showsTitle: fillsAvailableHeight
        )
    }
}

private struct InboxActionPanel: View {
    let task: ProjectBoardTask?
    @ObservedObject var viewModel: ProjectBoardViewModel
    @Binding var memoDraft: String
    @Binding var memoCaptureID: Int64?
    let voiceDetailAccessibilityIdentifier: String
    let accessibilityIdentifier: String
    let showsTitle: Bool
    @State private var isDeleteConfirmationPresented = false
    @State private var isRelatedSearchPresented = false
    @State private var isEditingTitle = false
    @State private var editedTitle = ""
    @State private var showsNote = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            InboxSelectedItemContext(
                task: task,
                viewModel: viewModel,
                // Voice intake owns capture metadata below, so only manual
                // items repeat their lightweight source and interpretation.
                manualSummary: task != nil && viewModel.selectedInboxCaptureRecords.isEmpty
                    ? task.map { viewModel.inboxTriageSummary(for: $0) }
                    : nil,
                showsTitle: showsTitle,
                onEditTitle: {
                    editedTitle = task?.title ?? ""
                    isEditingTitle = true
                },
                onShowNote: { showsNote = true },
                onSearchRelatedMaterials: { isRelatedSearchPresented = true },
                onDelete: { isDeleteConfirmationPresented = true }
            )

            if task != nil {
                InboxTriageActions(viewModel: viewModel)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("inbox-action-grid")
            }

            if let feedback = viewModel.inboxClassificationFeedback {
                HStack(spacing: 8) {
                    Label(feedback.message, systemImage: feedback.systemImage)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    if feedback.canUndo {
                        Button {
                            viewModel.undoLastInboxClassification()
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                        }
                        .help("Undo the last Inbox classification")
                        .accessibilityIdentifier("inbox-classification-undo")
                        .accessibilityHint("Restores the last classified Inbox item when possible.")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("inbox-classification-feedback")
            }

            InboxVoiceIntakeDetail(
                captures: viewModel.selectedInboxCaptureRecords,
                taskTitle: task?.title ?? localizedDisplay("Selected Inbox item"),
                memoDraft: $memoDraft,
                memoCaptureID: $memoCaptureID,
                accessibilityIdentifier: voiceDetailAccessibilityIdentifier,
                showsNote: showsNote,
                onSaveMemo: { memo in
                    viewModel.updateSelectedInboxCaptureMemo(memo)
                }
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
        .accessibilityLabel("Inbox classification actions")
        .accessibilityHint("Choose how to classify the selected Inbox item.")
        .confirmationDialog(
            "Delete Inbox Item?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                viewModel.deleteSelectedTask()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the selected Inbox item. You can undo the deletion from the Edit menu.")
        }
        .sheet(isPresented: $isRelatedSearchPresented) {
            InboxRelatedMaterialsSheet(task: task, viewModel: viewModel)
                .frame(minWidth: 420, minHeight: 300)
        }
        .alert("Edit Title", isPresented: $isEditingTitle) {
            TextField("Task title", text: $editedTitle)
            Button("Cancel", role: .cancel) {}
            Button("Save", action: saveEditedTitle)
        }
        // An opened note belongs to one item; the next selection starts calm.
        .onChange(of: task?.id) { _, _ in showsNote = false }
    }

    private func saveEditedTitle() {
        let title = editedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let task, !title.isEmpty else { return }
        viewModel.updateSelectedTask(
            title: title,
            detail: task.detail,
            status: task.status,
            priority: task.priority,
            dueAt: task.dueAt,
            recurrence: task.recurrence
        )
    }
}

/// Every way out of the Inbox, once each: keep it, date it, defer it, or file it.
private struct InboxTriageActions: View {
    @ObservedObject var viewModel: ProjectBoardViewModel

    private var destinationProjects: [ProjectBoardProject] {
        viewModel.snapshot.projects.filter { !$0.isArchived && $0.id != viewModel.inboxProject?.id }
    }

    var body: some View {
        // One choice per line beside the list, two or three across in an open card.
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 200), spacing: SuisuiSpacing.sm)],
            alignment: .leading,
            spacing: SuisuiSpacing.sm
        ) {
            action(
                "Convert to Task",
                systemImage: "checkmark.circle",
                shortcut: "1",
                identifier: "inbox-action-make-task",
                hint: "Classifies the selected Inbox item as a task in the local database.",
                isProminent: true,
                perform: viewModel.markSelectedTaskAsTask
            )
            action(
                "Schedule Today",
                systemImage: "sun.max",
                shortcut: "3",
                identifier: "inbox-action-schedule-today",
                hint: "Plans the selected Inbox item for today."
            ) {
                viewModel.scheduleSelectedTaskForToday()
            }
            action(
                "Review Later",
                systemImage: "clock",
                shortcut: "4",
                identifier: "inbox-action-review-later",
                hint: "Hides the selected Inbox item until tomorrow at 9:00."
            ) {
                viewModel.deferSelectedTaskForLater()
            }
            action(
                "Make Project",
                systemImage: "folder.badge.plus",
                shortcut: "2",
                identifier: "inbox-action-make-project",
                hint: "Creates a local project from the selected Inbox item.",
                perform: viewModel.convertSelectedTaskToProject
            )
            if !destinationProjects.isEmpty {
                Menu {
                    ForEach(destinationProjects) { project in
                        Button(project.title) {
                            viewModel.moveSelectedInboxTask(toProjectID: project.id)
                        }
                    }
                } label: {
                    Label("Move to Project", systemImage: "folder")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("inbox-action-move-to-project")
                .accessibilityHint("Files the selected Inbox item under an existing project.")
            }
        }
    }

    private func action(
        _ title: LocalizedStringKey,
        systemImage: String,
        shortcut: KeyEquivalent,
        identifier: String,
        hint: LocalizedStringKey,
        isProminent: Bool = false,
        perform: @escaping () -> Void
    ) -> some View {
        let button = Button(action: perform) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        return Group {
            if isProminent {
                button.buttonStyle(.suisuiPrimary)
            } else {
                button.buttonStyle(.suisuiSecondary)
            }
        }
        .keyboardShortcut(shortcut, modifiers: [.command, .control])
        .help(hint)
        .accessibilityIdentifier(identifier)
        .accessibilityHint(hint)
    }
}

private struct InboxRelatedMaterialsSheet: View {
    let task: ProjectBoardTask?
    @ObservedObject var viewModel: ProjectBoardViewModel

    private var relatedTasks: [ProjectBoardTask] {
        guard let task else { return [] }
        let terms = Set(task.title.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).map {
            String($0).lowercased()
        }.filter { $0.count > 2 })
        return viewModel.snapshot.projects
            .flatMap(\.tasks)
            .filter { candidate in
                candidate.id != task.id && terms.contains { term in
                    candidate.title.lowercased().contains(term)
                }
            }
            .prefix(10)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Search related past materials")
                .font(.title2.weight(.semibold))
            if relatedTasks.isEmpty {
                ContentUnavailableView("No related materials", systemImage: "magnifyingglass")
            } else {
                List(relatedTasks) { relatedTask in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(relatedTask.title)
                            .font(.title3.weight(.semibold))
                        Text(viewModel.projectTitle(for: relatedTask))
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(20)
        .accessibilityIdentifier("inbox-related-materials-sheet")
    }
}

private struct InboxSelectedItemContext: View {
    let task: ProjectBoardTask?
    @ObservedObject var viewModel: ProjectBoardViewModel
    let manualSummary: InboxTriageSummary?
    let showsTitle: Bool
    let onEditTitle: () -> Void
    let onShowNote: () -> Void
    let onSearchRelatedMaterials: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let task {
                HStack(alignment: .center, spacing: 8) {
                    Text(verbatim: origin(of: task))
                        .font(SuisuiTypography.metadata)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Menu("More", systemImage: "ellipsis") {
                        Button("Edit Title", systemImage: "pencil", action: onEditTitle)
                        if !viewModel.selectedInboxCaptureRecords.isEmpty {
                            Button("Show Note", systemImage: "note.text", action: onShowNote)
                        }
                        Button(
                            "Search related past materials",
                            systemImage: "magnifyingglass",
                            action: onSearchRelatedMaterials
                        )
                        .accessibilityIdentifier("inbox-action-search-related")
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                    }
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityIdentifier("inbox-selected-item-more")
                    .accessibilityLabel("More")
                }

                if showsTitle {
                    Text(task.title)
                        .font(SuisuiTypography.sectionTitle)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if viewModel.selectedInboxCaptureRecords.isEmpty {
                    let detail = normalizedInboxDetail(task.detail)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(detail)
                    }
                }

            } else {
                Text("Select an Inbox item to classify.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Interactive actions must remain separate AX descendants; combining
        // the context hid the visible More menu from VoiceOver and UI gates.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-selected-context")
    }

    /// Where the item came from and when, said once.
    private func origin(of task: ProjectBoardTask) -> String {
        if let capture = viewModel.selectedInboxCaptureRecords.first {
            guard let parsed = SuisuiTimestampDisplay.parse(capture.createdAt) else {
                return localizedDisplay("Voice Memo")
            }
            return localizedDisplay("Voice Memo · %@", SuisuiTimestampDisplay.time(parsed.date))
        }
        if let receivedAt = task.createdAt {
            return localizedDisplay("Received %@", SuisuiTimestampDisplay.absolute(receivedAt))
        }
        return localizedDisplay(manualSummary?.sourceLabel ?? "Voice")
    }
}

private func normalizedInboxDetail(_ detail: String) -> String {
    detail.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private struct InboxVoiceIntakeDetail: View {
    let captures: [InboxCaptureRecord]
    let taskTitle: String
    @Binding var memoDraft: String
    @Binding var memoCaptureID: Int64?
    let accessibilityIdentifier: String
    let showsNote: Bool
    let onSaveMemo: (String) -> Void
    @StateObject private var playback = InboxAudioPlaybackController.live()

    var body: some View {
        if let capture = captures.first {
            VStack(alignment: .leading, spacing: 12) {
                voicePlayback(capture)

                HStack {
                    Text("Inbox Transcript")
                        .font(.title3.weight(.semibold))
                    Spacer(minLength: 8)
                    Button("Copy") {
                        copyTranscript(transcriptReviewText(for: capture))
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("inbox-voice-transcript-copy")
                }

                Text(transcriptReviewText(for: capture))
                    .font(.body)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .accessibilityLabel("Transcript")
                    .accessibilityValue(transcriptReviewText(for: capture))
                    .accessibilityIdentifier("inbox-voice-transcript")

                detailSection(
                    title: localizedDisplay("Interpretation"),
                    value: interpretationReviewText(for: capture),
                    systemImage: interpretationSystemImage(for: capture)
                )
                .accessibilityIdentifier("inbox-voice-interpretation")

                // A saved note is part of the item; only an empty one waits
                // behind the More menu.
                if showsNote || !normalizedMemo(capture.memo).isEmpty {
                    memoEditor(for: capture)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(accessibilityIdentifier)
            .accessibilityLabel("Voice intake detail for \(taskTitle)")
            .accessibilityValue(captureAccessibilityValue(capture))
            .accessibilityHint("Summarizes the selected Inbox capture metadata for review.")
            .onAppear {
                resetMemoDraft(for: capture)
                playback.load(
                    captureID: capture.id,
                    fileURL: URL(fileURLWithPath: capture.audioFilePath),
                    fallbackDuration: capture.durationSeconds
                )
            }
            .onChange(of: capture.id) { _, _ in
                resetMemoDraft(for: capture)
                playback.load(
                    captureID: capture.id,
                    fileURL: URL(fileURLWithPath: capture.audioFilePath),
                    fallbackDuration: capture.durationSeconds
                )
            }
            .onDisappear {
                playback.stop()
            }
        }
    }

    private func copyTranscript(_ transcript: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(transcript, forType: .string)
        #endif
    }

    private func voicePlayback(_ capture: InboxCaptureRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    playback.toggle()
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(SuisuiBrand.soloBlue, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!playback.isPlayable)
                .accessibilityIdentifier("inbox-voice-playback-toggle")
                .accessibilityLabel(
                    playback.isRetryAvailable
                        ? "Retry voice memo"
                        : (playback.isPlaying ? "Pause voice memo" : "Play voice memo")
                )
                .accessibilityValue(playback.errorMessage ?? playbackAccessibilityValue)
                .help(playbackHelp)

                ZStack {
                    if let waveform = playback.waveform {
                        HStack(alignment: .center, spacing: 2) {
                            ForEach(waveform.indices, id: \.self) { index in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(index < Int(Double(waveform.count) * playbackProgress)
                                        ? SuisuiBrand.soloBlue
                                        : SuisuiBrand.soloBlue.opacity(0.38))
                                    .frame(
                                        maxWidth: .infinity,
                                        minHeight: 4,
                                        maxHeight: 4 + waveform[index] * 26
                                    )
                            }
                        }
                    } else {
                        ProgressView(value: playbackProgress)
                            .progressViewStyle(.linear)
                            .padding(.horizontal, 4)
                    }

                    // Keep the native slider as the hit-testing and AX layer,
                    // while the dense waveform owns the reference-matched
                    // visual track across the full available width.
                    Slider(
                        value: Binding(
                            get: { playback.currentTime },
                            set: { playback.seek(to: $0) }
                        ),
                        in: 0...max(playback.duration, 1)
                    )
                    .opacity(0.01)
                    .disabled(!playback.isSeekable)
                    .accessibilityIdentifier("inbox-voice-seek")
                    .accessibilityLabel("Voice memo position")
                    .accessibilityValue(
                        "\(localizedInboxCaptureDuration(playback.currentTime)) / \(localizedInboxCaptureDuration(playback.duration))"
                    )
                    .help("Changes the current Inbox recording position")
                }
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("inbox-voice-waveform")

                Text(localizedInboxCaptureDuration(playback.duration > 0 ? playback.duration : capture.durationSeconds))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
            }

            if let errorMessage = playback.errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("inbox-voice-playback-error")
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        // Preserve the following section's reference position while keeping
        // the visible player itself at 52px (32px content + 20px padding).
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-voice-transcript-preview")
        .accessibilityLabel("Voice memo playback")
        .accessibilityValue(playback.errorMessage ?? localizedDisplay(
            "Playable voice memo, duration %@",
            localizedInboxCaptureDuration(capture.durationSeconds)
        ))
    }

    private var playbackProgress: Double {
        guard playback.duration > 0 else { return 0 }
        return min(max(playback.currentTime / playback.duration, 0), 1)
    }

    private var playbackAccessibilityValue: String {
        "\(localizedInboxCaptureDuration(playback.currentTime)) / \(localizedInboxCaptureDuration(playback.duration))"
    }

    private var playbackHelp: String {
        if let errorMessage = playback.errorMessage {
            return errorMessage
        }
        if playback.isRetryAvailable {
            return String(localized: "Retries the selected Inbox recording")
        }
        return String(localized: "Plays or pauses the selected Inbox recording")
    }

    private func memoEditor(for capture: InboxCaptureRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("Note")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "note.text")
                    .foregroundStyle(.secondary)
            }

            TextEditor(text: $memoDraft)
                .font(.body)
                .frame(minHeight: 56, maxHeight: 76)
                .padding(4)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityIdentifier("inbox-voice-memo-editor")
                .accessibilityLabel("Inbox voice note")
                .accessibilityValue(normalizedMemo(memoDraft).isEmpty ? localizedDisplay("No memo yet.") : normalizedMemo(memoDraft))

            HStack {
                Text(localizedDisplay(normalizedMemo(capture.memo).isEmpty ? "No memo yet." : "Saved note available."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button {
                    onSaveMemo(memoDraft)
                } label: {
                    Label("Save Note", systemImage: "checkmark.circle")
                }
                .disabled(!memoHasChanges(for: capture))
                .help("Save the note on this Inbox voice capture")
                .accessibilityIdentifier("inbox-voice-memo-save")
                .accessibilityHint("Stores this note locally on the selected voice capture.")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-voice-memo")
    }

    private func captureAccessibilityValue(_ capture: InboxCaptureRecord) -> String {
        // Keep a parent summary for release marker scans while preserving child
        // identifiers for transcript, interpretation, playback, and memo controls.
        var values = [
            localizedDisplay("Source: %@", localizedInboxCaptureSource(capture.sourceKind)),
            localizedDisplay("Duration: %@", localizedInboxCaptureDuration(capture.durationSeconds)),
            localizedDisplay("Classification: %@", localizedInboxCaptureClassification(capture.classificationStatus)),
            localizedDisplay("Transcription: %@", localizedInboxCaptureTranscription(capture.transcriptionStatus)),
            localizedDisplay("Transcript: %@", transcriptReviewText(for: capture)),
            localizedDisplay("Interpretation: %@", interpretationReviewText(for: capture)),
            localizedDisplay("Review: %@", reviewStatusText(for: capture))
        ]
        if let memo = capture.memo {
            values.append(localizedDisplay("Memo: %@", memo))
        }
        return values.joined(separator: ", ")
    }

    private func resetMemoDraft(for capture: InboxCaptureRecord) {
        guard memoCaptureID != capture.id else {
            return
        }
        memoCaptureID = capture.id
        memoDraft = capture.memo ?? ""
    }

    private func memoHasChanges(for capture: InboxCaptureRecord) -> Bool {
        normalizedMemo(memoDraft) != normalizedMemo(capture.memo)
    }

    private func normalizedMemo(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func transcriptReviewText(for capture: InboxCaptureRecord) -> String {
        switch capture.transcriptionStatus {
        case .failed:
            return localizedDisplay("Transcript failed. Review the original voice memo before converting.")
        case .pending:
            return localizedDisplay("Transcript pending.")
        case .succeeded:
            let transcript = capture.transcript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return transcript.isEmpty ? localizedDisplay("Transcript is empty.") : transcript
        }
    }

    private func interpretationReviewText(for capture: InboxCaptureRecord) -> String {
        guard capture.transcriptionStatus != .failed else {
            return localizedDisplay("AI interpretation unavailable because transcription failed.")
        }
        let interpretation = capture.interpretationSummary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return interpretation.isEmpty ? localizedDisplay("No AI interpretation yet.") : interpretation
    }

    private func reviewStatusText(for capture: InboxCaptureRecord) -> String {
        switch capture.transcriptionStatus {
        case .failed:
            return localizedDisplay("Needs transcript review")
        case .pending:
            return localizedDisplay("Waiting for transcription")
        case .succeeded:
            return capture.interpretationSummary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? localizedDisplay("Ready for triage")
                : localizedDisplay("Transcript ready")
        }
    }

    private func interpretationSystemImage(for capture: InboxCaptureRecord) -> String {
        capture.interpretationSummary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? "sparkles"
            : "questionmark.bubble"
    }

    private func detailSection(title: String, value: String, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.body)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
