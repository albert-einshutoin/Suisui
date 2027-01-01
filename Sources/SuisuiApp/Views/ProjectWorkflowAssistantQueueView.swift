import Foundation
import SuisuiCore
import SwiftUI
import UniformTypeIdentifiers

struct AssistantQueueWorkflowView: View {
    private enum WorkflowFocus: Hashable {
        case triageControls
    }

    @ObservedObject var viewModel: ProjectBoardViewModel
    /// Recovery mode shows the queue without the board, so it has no history
    /// page to open.
    var onOpenAutomationActivity: (() -> Void)?
    /// Suggestions shown when "Approve all reschedules" was chosen; non-nil
    /// while confirming. Confirm approves exactly this set.
    @State private var pinnedReschedules: AssistantQueuePinnedItems?
    @State private var isSelecting = false
    @FocusState private var keyboardWorkflowFocus: WorkflowFocus?
    @AccessibilityFocusState private var accessibilityWorkflowFocus: WorkflowFocus?

    private var snapshot: AssistantQueueSnapshot {
        viewModel.assistantQueueSnapshot
    }

    // "waiting" and "blocked" are adjectives, so this needs no plural form —
    // only the app-language-aware lookup the rest of the surface uses.
    private var subtitle: String {
        let summary = localizedDisplay(
            "%d waiting, %d blocked",
            snapshot.waitingReviewCount,
            snapshot.blockedCount
        )
        guard snapshot.failedCount > 0 else { return summary }
        return summary + ", " + localizedDisplay("%d failed", snapshot.failedCount)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                SuisuiScreenHeader("Pending Actions", subtitle: subtitle) {
                    headerActions
                }

                Text("Nothing changes until you say OK.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("assistant-queue-boundary-note")

                // Keep triage reachable when the selected filter has no matches;
                // otherwise the user cannot switch back to a populated view.
                if snapshot.totalCount > 0 {
                    HStack(spacing: SuisuiSpacing.sm) {
                        AssistantQueueTriageControls(viewModel: viewModel)
                            .focusable()
                            .focused($keyboardWorkflowFocus, equals: .triageControls)
                            .accessibilityFocused($accessibilityWorkflowFocus, equals: .triageControls)
                        Spacer(minLength: 0)
                        Button(isSelecting ? "Stop Selecting" : "Select", action: toggleSelecting)
                            .accessibilityIdentifier("assistant-queue-select-mode")
                            .accessibilityHint("Shows a checkbox on each item so several can be deferred or rejected together.")
                    }
                    if isSelecting {
                        AssistantQueueBatchToolbar(viewModel: viewModel)
                    }
                }

                if let pinnedReschedules {
                    approveAllReschedulesConfirmation(pinnedReschedules)
                } else if viewModel.openRescheduleSuggestionIDs.count >= 2 {
                    Button {
                        pinnedReschedules = viewModel.pinnedOpenRescheduleSuggestions
                    } label: {
                        Label("Approve all reschedules", systemImage: "checkmark.seal.fill")
                    }
                    .disabled(viewModel.isApprovingAllRescheduleSuggestions)
                    .help("Approve every open reschedule suggestion one by one")
                    .accessibilityIdentifier("assistant-queue-approve-all-reschedules")
                    .accessibilityHint("Approves each open reschedule suggestion through the same per-item review path. Nothing runs until each item passes the execution gate.")
                }

                if snapshot.rows.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    // Keep all triage rows in the AX tree. LazyVStack omitted the
                    // failed landmark until scroll materialization, which broke
                    // visual evidence for the last queue state.
                    VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                        ForEach(snapshot.rows) { row in
                            AssistantQueueRow(
                                row: row,
                                viewModel: viewModel,
                                showsSelection: isSelecting,
                                focusWorkflowControls: focusTriageControls
                            )
                        }
                    }
                }
            }
            .padding(.vertical, SuisuiSpacing.xl)
            .suisuiPageColumn()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant-queue-workflow")
        .accessibilityLabel("Pending Actions")
        .accessibilityValue(subtitle)
        .accessibilityHint("Reviews proposed changes before execution.")
        // A filter change can hide pinned rows; core would then refuse the
        // approval, so close the confirmation instead of offering a dead end.
        .onChange(of: viewModel.assistantQueueViewFilter) { _, _ in
            pinnedReschedules = nil
        }
    }

    @ViewBuilder
    private var headerActions: some View {
        if let onOpenAutomationActivity {
            Button(action: onOpenAutomationActivity) {
                Label("Automation Activity", systemImage: "clock.arrow.circlepath")
                    .lineLimit(1)
                    .fixedSize()
            }
            .help("Shows what automations ran, with their receipts and usage.")
            .accessibilityIdentifier("assistant-queue-open-activity")
            .accessibilityHint("Shows what automations ran, with their receipts and usage.")
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if snapshot.totalCount > 0 {
            ContentUnavailableView(
                "No matching tasks",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Choose another filter to see queued work.")
            )
        } else {
            ContentUnavailableView(
                "Pending Actions is clear",
                systemImage: "checkmark.circle",
                description: Text("Voice plans, automation drafts, and connector writes appear here before execution.")
            )
        }
    }

    /// Leaving the mode also clears the choice, so a later visit cannot act on
    /// rows that were picked and forgotten.
    private func toggleSelecting() {
        if isSelecting {
            for id in viewModel.assistantQueueSelectedItemIDs {
                _ = viewModel.setAssistantQueueSelection(id: id, selected: false)
            }
        }
        isSelecting.toggle()
    }

    /// Lists exactly the suggestions the bulk approval walks, so the user sees
    /// what will be approved before the per-item approvals are recorded.
    private func approveAllReschedulesConfirmation(
        _ pinned: AssistantQueuePinnedItems
    ) -> some View {
        let preview = RescheduleApprovalPreview(
            openSuggestionIDs: pinned.ids,
            rows: snapshot.rows
        )
        return InlineActionConfirmation(
            title: localizedDisplay("Approve %d reschedule suggestions?", preview.count),
            message: localizedDisplay(
                "Each suggestion is approved one by one. Nothing runs until each item passes the execution gate."
            ),
            details: preview.details,
            confirmTitle: localizedDisplay("Approve all reschedules"),
            confirmSystemImage: "checkmark.seal.fill",
            cancelHint: localizedDisplay("Closes this confirmation without approving any reschedules."),
            isDestructive: false,
            accessibilityIdentifier: "assistant-queue-approve-all-reschedules-confirmation",
            confirmAction: {
                pinnedReschedules = nil
                _ = viewModel.approveRescheduleSuggestions(pinned: pinned)
            },
            cancelAction: { pinnedReschedules = nil }
        )
        .soloCard()
    }

    private func focusTriageControls() {
        Task { @MainActor in
            await Task.yield()
            keyboardWorkflowFocus = .triageControls
            accessibilityWorkflowFocus = .triageControls
        }
    }
}

private struct AssistantQueueTriageControls: View {
    @ObservedObject var viewModel: ProjectBoardViewModel

    var body: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            filterPicker
            sortPicker
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant-queue-triage-controls")
    }

    private var filterPicker: some View {
        Picker("Filter", selection: filterBinding) {
            ForEach(AssistantQueueViewFilter.allCases) { filter in
                Text(LocalizedStringKey(filter.title))
                    .tag(filter)
                    .accessibilityIdentifier(
                        "assistant-queue-filter-option-\(filter.rawValue)"
                    )
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("assistant-queue-filter")
        .accessibilityHint("Filters Assistant Queue rows without changing stored queue state.")
    }

    private var sortPicker: some View {
        Picker("Sort", selection: sortBinding) {
            ForEach(AssistantQueueSort.allCases) { sort in
                Text(LocalizedStringKey(sort.title)).tag(sort)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("assistant-queue-sort")
        .accessibilityHint("Sorts visible Assistant Queue rows.")
    }

    private var filterBinding: Binding<AssistantQueueViewFilter> {
        Binding(
            get: { viewModel.assistantQueueViewFilter },
            set: { viewModel.setAssistantQueueViewFilter($0) }
        )
    }

    private var sortBinding: Binding<AssistantQueueSort> {
        Binding(
            get: { viewModel.assistantQueueSort },
            set: { viewModel.setAssistantQueueSort($0) }
        )
    }
}

private struct AssistantQueueBatchToolbar: View {
    @ObservedObject var viewModel: ProjectBoardViewModel
    /// Selected rows shown when "Reject selected" was chosen; non-nil while
    /// confirming. Confirm rejects exactly this set, not later selections.
    @State private var pinnedReject: AssistantQueuePinnedItems?

    private var selectedCount: Int {
        viewModel.assistantQueueSelectedItemIDs.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            actionRow
            if let pinned = pinnedReject, !pinned.isEmpty {
                InlineActionConfirmation(
                    title: localizedCount(
                        pinned.count,
                        one: "Reject %d selected action?",
                        other: "Reject %d selected actions?"
                    ),
                    message: localizedDisplay(
                        "Rejected actions are marked rejected and will not run. Items that can no longer be rejected are left unchanged."
                    ),
                    confirmTitle: localizedDisplay("Reject selected"),
                    confirmSystemImage: "xmark.circle",
                    cancelHint: localizedDisplay("Closes this confirmation without rejecting the selected actions."),
                    accessibilityIdentifier: "assistant-queue-batch-reject-confirmation",
                    confirmAction: {
                        pinnedReject = nil
                        _ = viewModel.rejectAssistantQueueItems(pinned: pinned)
                    },
                    cancelAction: { pinnedReject = nil }
                )
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant-queue-batch-toolbar")
        .accessibilityLabel("Assistant Queue batch toolbar")
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Text(localizedDisplay("%d selected", selectedCount))
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Button {
                _ = viewModel.deferSelectedAssistantQueueItems()
            } label: {
                Label("Defer selected", systemImage: "clock")
            }
            .disabled(selectedCount == 0)
            .accessibilityIdentifier("assistant-queue-batch-defer")
            .accessibilityHint("Defers selected reviewable Assistant Queue items without approving or running them.")

            Button {
                pinnedReject = viewModel.pinnedSelectedAssistantQueueItems
            } label: {
                Label("Reject selected", systemImage: "xmark.circle")
            }
            .disabled(selectedCount == 0 || pinnedReject != nil)
            .accessibilityIdentifier("assistant-queue-batch-reject")
            .accessibilityHint("Rejects selected Assistant Queue items that are still rejectable.")
        }
    }
}

/// Used by the full queue and, one at a time, by Today.
struct AssistantQueueRow: View {
    private enum ActionFocus: Hashable {
        case editReason
        case primary
        case more
    }

    let row: AssistantQueueReadModelRow
    @ObservedObject var viewModel: ProjectBoardViewModel
    let showsSelection: Bool
    let focusWorkflowControls: () -> Void
    @State private var showsDetails = false
    @State private var isEditing = false
    @State private var draftReviewReason = ""
    @State private var draftRedactedSummary = ""
    @State private var expectedMutationRevision: String?
    @State private var hasEditConflict = false
    /// Revision shown when Reject was chosen; non-nil while confirming.
    @State private var pendingRejectRevision: String?
    @FocusState private var keyboardActionFocus: ActionFocus?
    @AccessibilityFocusState private var accessibilityActionFocus: ActionFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            HStack(alignment: .top, spacing: SuisuiSpacing.md) {
                if showsSelection {
                    Toggle("", isOn: selectionBinding)
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                        .controlSize(.large)
                        .accessibilityIdentifier("assistant-queue-select-\(row.id)")
                        .accessibilityLabel("Select Assistant Queue item")
                        .accessibilityValue(viewModel.assistantQueueSelectedItemIDs.contains(row.id) ? "Selected" : "Not selected")
                        .disabled(!isBatchSelectable)
                }

                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    // Waiting is why everything is here, so only other states
                    // are worth a badge.
                    if !isWaiting {
                        SuisuiStatusChip(text: localizedDisplay(row.stateLabel), tone: stateTone)
                    }

                    Text(localizedSettingsDisplay(row.title))
                        .font(SuisuiTypography.cardTitle)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("assistant-queue-row-heading-\(row.id)")

                    // The saved summary leaves the task out on purpose, but nobody
                    // should have to approve a move without seeing what moves.
                    if let proposedTask {
                        Text(verbatim: proposedTask.title)
                            .fontWeight(.medium)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("assistant-queue-task-\(row.id)")
                    }

                    Text(localizedSettingsDisplay(row.reviewReason))
                        .foregroundStyle(.secondary)
                        .lineLimit(showsDetails ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let blockingReason = row.blockingReason {
                        Label(localizedSettingsDisplay(blockingReason), systemImage: "exclamationmark.octagon")
                            .foregroundStyle(SuisuiTone.danger.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let receipt = row.latestReceipt {
                        AssistantQueueReceiptSummaryView(receipt: receipt, showsDetails: showsDetails)
                            .accessibilityIdentifier("assistant-queue-receipt-\(row.id)")
                    }

                    if showsDetails {
                        facts
                    }

                    if isEditing {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Review reason", text: $draftReviewReason, axis: .vertical)
                                .lineLimit(2...4)
                                .textFieldStyle(.roundedBorder)
                                .focused($keyboardActionFocus, equals: .editReason)
                                .accessibilityFocused($accessibilityActionFocus, equals: .editReason)
                                .accessibilityIdentifier("assistant-queue-edit-reason-\(row.id)")
                                .accessibilityHint("Updates the review reason and requires approval again.")
                                .disabled(!row.canEdit)

                            TextField("Redacted summary", text: $draftRedactedSummary, axis: .vertical)
                                .lineLimit(2...4)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("assistant-queue-edit-summary-\(row.id)")
                                .accessibilityHint("Updates only the redacted queue summary shown for review.")
                                .disabled(!row.canEdit)

                            HStack(spacing: 8) {
                                Button {
                                    guard let expectedMutationRevision else {
                                        hasEditConflict = true
                                        focusAction(afterYieldOn: .editReason)
                                        return
                                    }
                                    if viewModel.editAssistantQueueItem(
                                        id: row.id,
                                        expectedMutationRevision: expectedMutationRevision,
                                        reviewReason: draftReviewReason,
                                        redactedSummary: draftRedactedSummary
                                    ) {
                                        hasEditConflict = false
                                        isEditing = false
                                        if viewModel.assistantQueueViewFilter.states.contains(.waitingReview) {
                                            focusAfterEditing()
                                        } else {
                                            focusWorkflowControls()
                                        }
                                    } else {
                                        // Keeping the failed edit visible and focused prevents
                                        // users from losing review context before retrying.
                                        // Today shows this row while the queue's own
                                        // filter may exclude it, so both lists count.
                                        let latestRevision = (viewModel.assistantQueueSnapshot.rows
                                            + viewModel.assistantQueueAttentionRows)
                                            .first { $0.id == row.id }?
                                            .mutationRevision
                                        hasEditConflict = latestRevision != expectedMutationRevision
                                        keyboardActionFocus = .editReason
                                        accessibilityActionFocus = .editReason
                                    }
                                } label: {
                                    Label("Save", systemImage: "checkmark")
                                }
                                .accessibilityIdentifier("assistant-queue-edit-save-\(row.id)")
                                .accessibilityHint("Saves edited review details and clears any prior queue approval.")
                                .disabled(
                                    hasEditConflict
                                        || !row.canEdit
                                        || expectedMutationRevision == nil
                                )

                                Button {
                                    draftReviewReason = row.reviewReason
                                    draftRedactedSummary = row.redactedSummary
                                    expectedMutationRevision = row.mutationRevision
                                    hasEditConflict = false
                                    isEditing = false
                                    focusAfterEditing()
                                } label: {
                                    Label("Cancel", systemImage: "xmark")
                                }
                                .accessibilityIdentifier("assistant-queue-edit-cancel-\(row.id)")
                                .accessibilityHint("Discards local edits to this review form.")
                            }

                            if !row.canEdit {
                                Label(
                                    "This item can no longer be edited. Cancel to keep the latest queue state.",
                                    systemImage: "lock"
                                )
                                .font(.body)
                                .foregroundStyle(SuisuiTone.caution.color)
                            } else if hasEditConflict {
                                HStack(spacing: 8) {
                                    Label(
                                        "This item changed in another window. Reload the latest details before saving.",
                                        systemImage: "arrow.triangle.2.circlepath"
                                    )
                                    .font(.body)
                                    .foregroundStyle(SuisuiTone.caution.color)

                                    Button("Reload latest") {
                                        draftReviewReason = row.reviewReason
                                        draftRedactedSummary = row.redactedSummary
                                        expectedMutationRevision = row.mutationRevision
                                        hasEditConflict = false
                                        focusAction(afterYieldOn: .editReason)
                                    }
                                    .accessibilityIdentifier("assistant-queue-edit-reload-\(row.id)")
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Spacer(minLength: 8)
            }

            HStack(spacing: SuisuiSpacing.sm) {
                // Most reviews end in "do it", so that is the one button that
                // stands out. Approving without running waits in the menu.
                if offersApproveAndRun {
                    approveAndRunButton
                        .buttonStyle(.suisuiPrimary)
                        .focused($keyboardActionFocus, equals: .primary)
                        .accessibilityFocused($accessibilityActionFocus, equals: .primary)
                } else if let primary = actionPresentation.primaryAction {
                    primaryAction(primary)
                        .buttonStyle(.suisuiPrimary)
                        .focused($keyboardActionFocus, equals: .primary)
                        .accessibilityFocused($accessibilityActionFocus, equals: .primary)
                }

                if !actionPresentation.secondaryActions.isEmpty {
                    Menu {
                        if offersApproveAndRun {
                            approveButton
                        }
                        ForEach(actionPresentation.secondaryActions, id: \.self) { action in
                            secondaryAction(action)
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                    .fixedSize()
                    .focused($keyboardActionFocus, equals: .more)
                    .accessibilityFocused($accessibilityActionFocus, equals: .more)
                    .help("More Assistant Queue actions")
                    .accessibilityIdentifier("assistant-queue-more-\(row.id)")
                }

                Spacer(minLength: 0)

                Button(showsDetails ? "Hide Details" : "Details") {
                    showsDetails.toggle()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("assistant-queue-details-\(row.id)")
            }

            if pendingRejectRevision != nil {
                InlineActionConfirmation(
                    title: localizedDisplay("Reject this action?"),
                    message: localizedDisplay(
                        "It is marked rejected and will not run."
                    ),
                    confirmTitle: localizedDisplay("Reject"),
                    confirmSystemImage: "xmark.circle",
                    cancelHint: localizedDisplay("Closes this confirmation without rejecting the action."),
                    accessibilityIdentifier: "assistant-queue-reject-confirmation-\(row.id)",
                    confirmAction: confirmReject,
                    cancelAction: { pendingRejectRevision = nil }
                )
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant-queue-row-\(row.id)")
        .accessibilityLabel(localizedSettingsDisplay(row.title))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Review this pending action before execution.")
        .onChange(of: row.state) { _, _ in
            markEditConflictIfNeeded()
        }
        .onChange(of: actionPresentation) { _, _ in
            markEditConflictIfNeeded()
        }
        .onChange(of: row.mutationRevision) { _, _ in
            markEditConflictIfNeeded()
        }
    }

    private var offersApproveAndRun: Bool {
        actionPresentation.primaryAction == .approve && row.canApproveAndRun
    }

    /// Facts a careful reviewer wants, kept out of the way of everyone else.
    private var facts: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            Label(localizedDisplay("Risk: %@", localizedRiskLabel(row.riskLabel)), systemImage: "shield")
            if !row.capabilityLabels.isEmpty {
                Label(capabilitySummary, systemImage: "key")
                    .help(row.capabilityLabels.joined(separator: ", "))
            }
            if let sourcePreview = row.sourcePreview, !sourcePreview.isEmpty {
                Label(sourcePreview, systemImage: "quote.bubble")
            }
            if let costPreviewLabel = row.costPreviewLabel, !costPreviewLabel.isEmpty {
                Label(costPreviewLabel, systemImage: "chart.bar.doc.horizontal")
            }
        }
        .font(SuisuiTypography.metadata)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant-queue-facts-\(row.id)")
    }

    // Stage-specific presentation keeps the regular approval/run controls
    // constrained; the combined action below still uses the same revision gate.
    private var actionPresentation: AssistantQueueRowActionPresentation {
        AssistantQueueRowActionPresentation.make(for: row)
    }

    @ViewBuilder
    private func primaryAction(
        _ action: AssistantQueueRowActionPresentation.Action
    ) -> some View {
        switch action {
        case .approve:
            approveButton
        case .run:
            runButton
        case .reopen:
            reopenButton
        case .edit, .defer, .reject:
            EmptyView()
        }
    }

    @ViewBuilder
    private func secondaryAction(
        _ action: AssistantQueueRowActionPresentation.Action
    ) -> some View {
        switch action {
        case .approve, .run, .reopen:
            EmptyView()
        case .edit:
            editButton
        case .defer:
            deferButton
        case .reject:
            Button(role: .destructive) {
                pendingRejectRevision = row.mutationRevision
            } label: {
                Label("Reject", systemImage: "xmark.circle")
            }
            .disabled(row.mutationRevision == nil)
            .help("Reject this queue item")
            .accessibilityIdentifier("assistant-queue-reject-\(row.id)")
            .accessibilityHint("Marks this generated work rejected without running it.")
        }
    }

    private func confirmReject() {
        guard let revision = pendingRejectRevision else { return }
        pendingRejectRevision = nil
        _ = viewModel.rejectAssistantQueueItem(
            id: row.id,
            expectedMutationRevision: revision
        )
    }

    private var approveButton: some View {
        Button {
            guard let mutationRevision = row.mutationRevision else {
                return
            }
            _ = viewModel.approveAssistantQueueItem(
                id: row.id,
                expectedMutationRevision: mutationRevision
            )
        } label: {
            Label(offersApproveAndRun ? "Approve only" : "Approve", systemImage: "checkmark.seal")
        }
        .help("Approve this queue item without running it")
        .disabled(row.mutationRevision == nil)
        .accessibilityIdentifier("assistant-queue-approve-\(row.id)")
        .accessibilityHint("Records approval intent. Execution still requires the review gate.")
    }

    private var approveAndRunButton: some View {
        Button {
            guard let mutationRevision = row.mutationRevision else {
                return
            }
            _ = viewModel.approveAndRunAssistantQueueItem(
                id: row.id,
                expectedMutationRevision: mutationRevision
            )
        } label: {
            Label("Approve & Run", systemImage: "checkmark.seal.fill")
        }
        .help("Approve this pending action and run it through the execution gate")
        .disabled(row.mutationRevision == nil)
        .accessibilityIdentifier("assistant-queue-approve-and-run-\(row.id)")
        .accessibilityHint("Records approval, then runs the reviewed action through the execution gate and records a receipt.")
    }

    private var runButton: some View {
        Button {
            guard let mutationRevision = row.mutationRevision else {
                return
            }
            _ = viewModel.runAssistantQueueItem(
                id: row.id,
                expectedMutationRevision: mutationRevision
            )
        } label: {
            Label("Run", systemImage: "play.fill")
        }
        .disabled(row.mutationRevision == nil)
        .help("Run this approved item through the execution gate")
        .accessibilityIdentifier("assistant-queue-run-\(row.id)")
        .accessibilityHint("Executes approved generated work through the review gate and records a receipt.")
    }

    private var reopenButton: some View {
        Button {
            guard let mutationRevision = row.mutationRevision else {
                return
            }
            _ = viewModel.retryAssistantQueueItem(
                id: row.id,
                expectedMutationRevision: mutationRevision
            )
        } label: {
            Label("Reopen", systemImage: "arrow.clockwise")
        }
        .disabled(row.mutationRevision == nil)
        .help("Reopen this failed item for review before running it again")
        .accessibilityIdentifier("assistant-queue-retry-\(row.id)")
        .accessibilityHint("Returns failed generated work to review. It does not run until approved again.")
    }

    private var editButton: some View {
        Button {
            openEditForm()
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        .help("Edit review details before approving this queue item")
        .accessibilityIdentifier("assistant-queue-edit-\(row.id)")
        .accessibilityHint("Edits the review reason and redacted summary without changing raw action arguments.")
    }

    private var deferButton: some View {
        Button {
            guard let mutationRevision = row.mutationRevision else {
                return
            }
            _ = viewModel.deferAssistantQueueItem(
                id: row.id,
                expectedMutationRevision: mutationRevision
            )
        } label: {
            Label("Defer", systemImage: "clock")
        }
        .disabled(row.mutationRevision == nil)
        .help("Review this queue item later")
        .accessibilityIdentifier("assistant-queue-defer-\(row.id)")
        .accessibilityHint("Keeps this generated work in the local queue for later review.")
    }

    private func openEditForm() {
        if !isEditing {
            draftReviewReason = row.reviewReason
            draftRedactedSummary = row.redactedSummary
            expectedMutationRevision = row.mutationRevision
            hasEditConflict = false
            isEditing = true
        }
        focusAction(afterYieldOn: .editReason)
    }

    private func focusAction(afterYieldOn action: ActionFocus) {
        Task { @MainActor in
            await Task.yield()
            keyboardActionFocus = action
            accessibilityActionFocus = action
        }
    }

    private func focusAfterEditing() {
        if !actionPresentation.secondaryActions.isEmpty {
            focusAction(afterYieldOn: .more)
        } else if actionPresentation.primaryAction != nil {
            focusAction(afterYieldOn: .primary)
        } else {
            // State-changing saves can remove this row from the active filter.
            // Move focus to a stable workflow control instead of a stale row.
            focusWorkflowControls()
        }
    }

    private func markEditConflictIfNeeded() {
        guard isEditing else {
            return
        }
        // Preserve local draft text when another window updates the same item;
        // only an explicit reload may replace reviewer input with durable data.
        hasEditConflict = true
        focusAction(afterYieldOn: .editReason)
    }

    private var isBatchSelectable: Bool {
        (row.canDefer || row.canReject) && row.mutationRevision != nil
    }

    private var isWaiting: Bool {
        switch row.state {
        case .captured, .interpreted, .drafted, .waitingReview: true
        case .blocked, .failed, .approved, .rejected, .deferred, .done, .running: false
        }
    }

    private var stateTone: SuisuiTone {
        switch row.state {
        case .blocked, .failed:
            .danger
        case .approved, .done:
            .positive
        case .running:
            .caution
        case .rejected, .deferred, .captured, .interpreted, .drafted, .waitingReview:
            .neutral
        }
    }

    private var proposedTask: ProjectBoardTask? {
        viewModel.taskProposedForRescheduling(byQueueItemID: row.id)
    }

    private var capabilitySummary: String {
        row.capabilityLabels.map(localizedCapabilityLabel).joined(separator: ", ")
    }

    private var accessibilityValue: String {
        var values = [
            localizedDisplay("State: %@", localizedDisplay(row.stateLabel)),
            localizedDisplay("Risk: %@", localizedRiskLabel(row.riskLabel)),
            localizedDisplay("Reason: %@", localizedSettingsDisplay(row.reviewReason))
        ]
        if let sourcePreview = row.sourcePreview {
            values.append(localizedDisplay("Source: %@", sourcePreview))
        }
        if !row.capabilityLabels.isEmpty {
            values.append(localizedDisplay("Capabilities: %@", capabilitySummary))
        }
        if let blockingReason = row.blockingReason {
            values.append(localizedDisplay("Blocked: %@", localizedSettingsDisplay(blockingReason)))
        }
        if let receipt = row.latestReceipt {
            values.append(localizedDisplay("Receipt: %@", localizedDisplay(receipt.statusLabel)))
            values.append(receipt.outputSummary)
        }
        return values.joined(separator: ", ")
    }

    private var selectionBinding: Binding<Bool> {
        Binding(
            get: { viewModel.assistantQueueSelectedItemIDs.contains(row.id) },
            set: { selected in
                _ = viewModel.setAssistantQueueSelection(id: row.id, selected: selected)
            }
        )
    }
}

private struct AssistantQueueReceiptSummaryView: View {
    let receipt: AssistantQueueReceiptSummary
    let showsDetails: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(localizedDisplay("Receipt: %@", localizedDisplay(receipt.statusLabel)), systemImage: receiptSystemImage)
                .font(SuisuiTypography.metadata.weight(.semibold))
                .foregroundStyle(receiptTone.color)

            Text(receipt.outputSummary)
                .lineLimit(showsDetails ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)

            if showsDetails {
                Text(verbatim: "\(String(format: String(localized: "%d actions recorded"), receipt.actionCount)) · \(localizedDisplay(receipt.usageLabel))")
                Text(localizedDisplay("Receipt ID: %@", receipt.id))
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
        .font(SuisuiTypography.metadata)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Assistant Queue execution receipt")
        .accessibilityValue(accessibilityValue)
    }

    private var receiptSystemImage: String {
        switch receipt.status {
        case .succeeded:
            "checkmark.circle"
        case .failed:
            "exclamationmark.triangle"
        case .running:
            "arrow.triangle.2.circlepath"
        case .canceled:
            "stop.circle"
        case .skipped:
            "forward.end"
        case .notStarted:
            "circle"
        }
    }

    private var receiptTone: SuisuiTone {
        switch receipt.status {
        case .succeeded:
            .positive
        case .failed:
            .danger
        case .running:
            .caution
        case .canceled, .skipped, .notStarted:
            .neutral
        }
    }

    private var accessibilityValue: String {
        [
            localizedDisplay("Receipt: %@", localizedDisplay(receipt.statusLabel)),
            String(format: String(localized: "%d actions recorded"), receipt.actionCount),
            localizedDisplay(receipt.usageLabel),
            receipt.outputSummary,
            localizedDisplay("Receipt ID: %@", receipt.id)
        ].joined(separator: ", ")
    }
}
