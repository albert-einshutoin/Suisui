import Foundation
import SuisuiCore
import SwiftUI
import UniformTypeIdentifiers

/// Automation Activity is intentionally separate from completed work: a
/// successful execution receipt is audit evidence, not proof that a user's
/// task or project reached its completed state.
struct ProjectWorkflowAutomationActivityView: View {
    @ObservedObject var viewModel: ProjectBoardViewModel
    let appSettings: AppSettings
    /// Tool names and digests are for checking a run, not for reading the list.
    @State private var showsAuditDetail = false
    @State private var isExportingExecutionReceipts = false
    @State private var executionReceiptExportDocument = ExecutionReceiptHistoryFileDocument(data: Data())

    init(
        viewModel: ProjectBoardViewModel,
        appSettings: AppSettings = .default
    ) {
        self.viewModel = viewModel
        self.appSettings = appSettings
    }

    var body: some View {
        CockpitPage {
            SuisuiScreenHeader(
                "Automation Activity",
                subtitle: localizedDisplay("What AI did for you. Finished tasks are listed under Completed.")
            ) {
                HStack(spacing: SuisuiSpacing.sm) {
                    filterMenu
                    exportButton
                }
            }
            activityList
        } rail: {
            ExecutionUsageMeterSummaryView(
                snapshot: viewModel.executionUsageMeterSnapshot,
                managedAIBilling: appSettings.managedAIBilling
            )
            .accessibilityIdentifier("ai-usage-meter-summary")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("automation-activity-workflow")
        .onAppear {
            viewModel.refreshExecutionReceiptAuditSnapshotsIfNeeded()
        }
        .fileExporter(
            isPresented: $isExportingExecutionReceipts,
            document: executionReceiptExportDocument,
            contentType: .json,
            defaultFilename: executionReceiptDefaultExportFilename
        ) { result in
            switch result {
            case .success:
                viewModel.recordExecutionReceiptHistoryExportCompleted()
                executionReceiptExportDocument = ExecutionReceiptHistoryFileDocument(data: Data())
            case .failure(let error):
                viewModel.recordExecutionReceiptHistoryFileFailure(error)
            }
        }
    }

    private var activityList: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            TextField("Search AI activity", text: searchText)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .accessibilityIdentifier("execution-receipt-search-field")

            if let exportMessage = viewModel.executionReceiptHistoryExportMessage {
                Label(exportMessage, systemImage: "doc.text")
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("execution-receipt-export-message")
            }
            if let unavailableMessage = viewModel.executionReceiptHistorySnapshot.unavailableMessage {
                ContentUnavailableView(
                    "AI activity is unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(unavailableMessage)
                )
            } else if viewModel.executionReceiptHistorySnapshot.rows.isEmpty {
                // "Nothing yet" would be untrue while a search hides the rest.
                if isNarrowed {
                    ContentUnavailableView("No matching activity", systemImage: "magnifyingglass")
                } else {
                    ContentUnavailableView(
                        "No AI activity yet",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("AI activity appears here after approved AI work runs.")
                    )
                }
            } else {
                ForEach(viewModel.executionReceiptHistorySnapshot.rows) { row in
                    ExecutionReceiptHistoryRowView(row: row, showsAuditDetail: showsAuditDetail)
                        .soloCard()
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recent AI Activity")
        .accessibilityIdentifier("recent-ai-receipts")
    }

    private var filterMenu: some View {
        Menu {
            Picker("Status", selection: statusFilter) {
                Text("All Statuses").tag(Optional<ExecutionReceiptStatus>.none)
                ForEach([ExecutionReceiptStatus.succeeded, .failed, .canceled, .running], id: \.self) { status in
                    Text(Self.title(for: status)).tag(Optional(status))
                }
            }
            .accessibilityIdentifier("execution-receipt-status-filter")
            Picker("References", selection: referenceFilter) {
                Text("All References").tag(Optional<ExecutionReceiptReferenceKind>.none)
                ForEach(
                    [ExecutionReceiptReferenceKind.task, .project, .document, .reminder, .calendarEvent, .developmentBranch, .pullRequest],
                    id: \.self
                ) { kind in
                    Text(Self.title(for: kind)).tag(Optional(kind))
                }
            }
            .accessibilityIdentifier("execution-receipt-reference-filter")
            Divider()
            Toggle("Show Details", isOn: $showsAuditDetail)
                .accessibilityIdentifier("execution-receipt-show-details")
        } label: {
            Label {
                // The button names what is narrowed, so a short list is never a mystery.
                Text(verbatim: filterMenuTitle)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityIdentifier("execution-receipt-filter-menu")
    }

    private var exportButton: some View {
        Button {
            viewModel.prepareExecutionReceiptHistoryExport()
            guard let data = viewModel.executionReceiptHistoryExportData else {
                return
            }
            executionReceiptExportDocument = ExecutionReceiptHistoryFileDocument(data: data)
            isExportingExecutionReceipts = true
        } label: {
            Label("Export JSON", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
        .disabled(viewModel.executionReceiptHistorySnapshot.rows.isEmpty)
        .accessibilityIdentifier("execution-receipt-export-button")
    }

    private var searchText: Binding<String> {
        Binding(
            get: { viewModel.executionReceiptHistorySearchText },
            set: { viewModel.setExecutionReceiptHistorySearchText($0) }
        )
    }

    private var statusFilter: Binding<ExecutionReceiptStatus?> {
        Binding(
            get: { viewModel.executionReceiptHistoryStatusFilter },
            set: { viewModel.setExecutionReceiptHistoryStatusFilter($0) }
        )
    }

    private var referenceFilter: Binding<ExecutionReceiptReferenceKind?> {
        Binding(
            get: { viewModel.executionReceiptHistoryReferenceKindFilter },
            set: { viewModel.setExecutionReceiptHistoryReferenceKindFilter($0) }
        )
    }

    private var isNarrowed: Bool {
        !viewModel.executionReceiptHistorySearchText.isEmpty
            || viewModel.executionReceiptHistoryStatusFilter != nil
            || viewModel.executionReceiptHistoryReferenceKindFilter != nil
    }

    private var filterMenuTitle: String {
        let active = [
            viewModel.executionReceiptHistoryStatusFilter.map(Self.title(for:)),
            viewModel.executionReceiptHistoryReferenceKindFilter.map(Self.title(for:))
        ].compactMap { $0 }
        return active.isEmpty ? localizedDisplay("Filter") : active.joined(separator: " · ")
    }

    private static func title(for status: ExecutionReceiptStatus) -> String {
        switch status {
        case .notStarted: localizedDisplay("Not Started")
        case .running: localizedDisplay("Running")
        case .succeeded: localizedDisplay("Succeeded")
        case .failed: localizedDisplay("Failed")
        case .skipped: localizedDisplay("Skipped")
        case .canceled: localizedDisplay("Canceled")
        }
    }

    private static func title(for referenceKind: ExecutionReceiptReferenceKind) -> String {
        switch referenceKind {
        case .unknown: localizedDisplay("Unknown")
        case .assistantQueue: localizedDisplay("Pending Actions")
        case .actionPlan: localizedDisplay("Action Plan")
        case .reviewSession: localizedDisplay("Review Session")
        case .task: localizedDisplay("Task")
        case .project: localizedDisplay("Project")
        case .document: localizedDisplay("Document")
        case .calendarEvent: localizedDisplay("Calendar Event")
        case .notification: localizedDisplay("Notification")
        case .reminder: localizedDisplay("Reminder")
        case .developmentBranch: localizedDisplay("Development Branch")
        case .developmentBaseBranch: localizedDisplay("Development Base Branch")
        case .developmentCommit: localizedDisplay("Development Commit")
        case .file: localizedDisplay("File")
        case .pullRequest: localizedDisplay("Pull Request")
        case .externalMCP: localizedDisplay("External MCP")
        }
    }

    private var executionReceiptDefaultExportFilename: String {
        "suisui-receipts-\(Self.exportDateFormatter.string(from: Date())).json"
    }

    private static let exportDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
