import Foundation
import SuisuiCore
import SwiftUI

/// Every task matching one saved filter, with the same rows as Today and Inbox.
struct SmartListWorkflowView: View {
    let smartList: SmartList
    @ObservedObject var viewModel: ProjectBoardViewModel
    let timeZoneIdentifier: String
    let onOpenTaskInspector: (Int64) -> Void

    var body: some View {
        let tasks = smartList.matchingTasks(
            in: viewModel.snapshot,
            now: VisualEvidenceRuntimeContext.referenceDate(),
            timeZoneIdentifier: timeZoneIdentifier
        )
        ScrollView {
            VStack(alignment: .leading, spacing: SuisuiSpacing.xl) {
                SuisuiScreenHeader(
                    LocalizedStringKey(smartList.name),
                    subtitle: localizedDisplay("%d matching tasks", tasks.count)
                )

                if tasks.isEmpty {
                    ContentUnavailableView(
                        "No matching tasks",
                        systemImage: "line.3.horizontal.decrease.circle",
                        description: Text("Tasks matching this smart list appear here as projects change.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(tasks) { task in
                            ProjectBoardTaskRow(
                                task: task,
                                note: viewModel.projectTitle(for: task),
                                isSelected: viewModel.selectedTaskID == task.id,
                                completionIdentifierPrefix: "workflow-task-completion",
                                openIdentifier: "workflow-task-row-\(task.id)",
                                onToggleCompletion: { viewModel.toggleTaskCompletion(id: task.id) },
                                onOpen: { onOpenTaskInspector(task.id) }
                            )
                        }
                    }
                    .soloCard()
                }
            }
            .padding(.vertical, SuisuiSpacing.xl)
            .suisuiPageColumn()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smart-list-workflow")
        .accessibilityLabel(localizedDisplay("Smart list %@", localizedDisplay(smartList.name)))
        .accessibilityHint("Lists local tasks matching the selected smart list filter.")
    }
}

/// Small creation sheet for a saved smart list. Empty status/priority
/// selections mean "no constraint" so a name plus any single criterion is
/// enough to save a useful list.
struct SmartListEditorSheet: View {
    let onSave: (SmartList) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var selectedStatuses: Set<ProjectTaskStatus> = []
    @State private var selectedPriorities: Set<ProjectTaskPriority> = []
    @State private var isDueWithinEnabled = false
    @State private var dueWithinDays = 7
    @State private var isOverdueOnly = false
    @State private var searchText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("New Smart List") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("smart-list-name")
                }

                Section("Statuses") {
                    ForEach(ProjectTaskStatus.allCases) { status in
                        Toggle(isOn: statusBinding(status)) {
                            Text(LocalizedStringKey(status.title))
                        }
                        .accessibilityIdentifier("smart-list-status-\(status.rawValue)")
                    }
                }

                Section("Priorities") {
                    ForEach(ProjectTaskPriority.allCases) { priority in
                        Toggle(isOn: priorityBinding(priority)) {
                            Text(LocalizedStringKey(priority.label))
                        }
                        .accessibilityIdentifier("smart-list-priority-\(priority.rawValue)")
                    }
                }

                Section("Due") {
                    Toggle(isOn: $isDueWithinEnabled) {
                        Text("Due within days")
                    }
                    .accessibilityIdentifier("smart-list-due-within-toggle")

                    Stepper(value: $dueWithinDays, in: 1...365) {
                        Text(localizedDisplay("Due within %d days", dueWithinDays))
                    }
                    .disabled(!isDueWithinEnabled)
                    .accessibilityIdentifier("smart-list-due-within-stepper")

                    Toggle(isOn: $isOverdueOnly) {
                        Text("Overdue only")
                    }
                    .accessibilityIdentifier("smart-list-overdue-toggle")
                }

                Section("Search") {
                    TextField("Search text", text: $searchText)
                        .accessibilityIdentifier("smart-list-search")
                }
            }
            .formStyle(.grouped)

            HStack(spacing: SuisuiSpacing.sm) {
                Spacer(minLength: 0)
                Button("Cancel", action: onCancel)
                    .buttonStyle(.suisuiSecondary)
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityIdentifier("smart-list-cancel")
                    .accessibilityHint("Closes the sheet without saving a smart list.")

                Button("Save Smart List", action: save)
                    .buttonStyle(.suisuiPrimary)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("Saves this smart list to local app storage")
                    .accessibilityIdentifier("smart-list-save")
                    .accessibilityHint("Saves this smart list to local app storage.")
            }
            .padding(SuisuiSpacing.lg)
        }
        .frame(minWidth: 420, minHeight: 520)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smart-list-editor")
        .accessibilityLabel("New Smart List")
    }

    private func statusBinding(_ status: ProjectTaskStatus) -> Binding<Bool> {
        Binding(
            get: { selectedStatuses.contains(status) },
            set: { isOn in
                if isOn {
                    selectedStatuses.insert(status)
                } else {
                    selectedStatuses.remove(status)
                }
            }
        )
    }

    private func priorityBinding(_ priority: ProjectTaskPriority) -> Binding<Bool> {
        Binding(
            get: { selectedPriorities.contains(priority) },
            set: { isOn in
                if isOn {
                    selectedPriorities.insert(priority)
                } else {
                    selectedPriorities.remove(priority)
                }
            }
        )
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return
        }
        let trimmedSearchText = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let criteria = SmartListCriteria(
            statuses: selectedStatuses.isEmpty ? nil : selectedStatuses,
            priorities: selectedPriorities.isEmpty ? nil : selectedPriorities,
            dueWithinDays: isDueWithinEnabled ? dueWithinDays : nil,
            overdueOnly: isOverdueOnly,
            searchText: trimmedSearchText.isEmpty ? nil : trimmedSearchText
        )
        onSave(SmartList(id: UUID().uuidString, name: trimmedName, criteria: criteria))
    }
}
