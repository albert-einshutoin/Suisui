import SuisuiCore
import SwiftUI

/// Today's remaining tasks: the ones with no set time that nothing above is
/// already asking about, so no task appears twice on the screen.
struct TodayDashboardTaskListView: View {
    let tasks: [ProjectBoardTask]
    let selectedTaskID: Int64?
    let showsCompletedTasks: Bool
    let projectTitle: (ProjectBoardTask) -> String
    let setShowsCompletedTasks: (Bool) -> Void
    let toggleCompletion: (Int64) -> Void
    let selectTask: (ProjectBoardTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack(spacing: SuisuiSpacing.sm) {
                Text("Anytime Today")
                    .font(SuisuiTypography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                if !tasks.isEmpty {
                    Text("\(tasks.count)")
                        .font(SuisuiTypography.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(localizedTaskCount(tasks.count))
                }
                Spacer(minLength: 0)
                Toggle(
                    "Show Done",
                    isOn: Binding(get: { showsCompletedTasks }, set: setShowsCompletedTasks)
                )
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("workflow-show-completed-toggle")
            }
            if tasks.isEmpty {
                Text("Nothing else for today")
                    .font(SuisuiTypography.body)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, SuisuiSpacing.sm)
            } else {
                taskRows
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-task-list")
    }

    private var taskRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(tasks) { task in
                ProjectBoardTaskRow(
                    task: task,
                    note: note(for: task),
                    isSelected: selectedTaskID == task.id,
                    completionIdentifierPrefix: "workflow-task-completion",
                    openIdentifier: "today-task-open-\(task.id)",
                    onToggleCompletion: { toggleCompletion(task.id) },
                    onOpen: { selectTask(task) }
                )
            }
        }
    }

    /// The project, plus the status only when it differs from plain "to do".
    private func note(for task: ProjectBoardTask) -> String? {
        var parts = [projectTitle(task)]
        switch task.status {
        case .backlog, .planned, .done: break
        case .inProgress, .blocked: parts.append(localizedDisplay(task.status.title))
        }
        let note = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return note.isEmpty ? nil : note
    }
}
