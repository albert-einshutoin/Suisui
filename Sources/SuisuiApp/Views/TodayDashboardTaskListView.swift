import SuisuiCore
import SwiftUI

struct TodayDashboardTaskListView: View {
    let tasks: [ProjectBoardTask]
    let rows: [TodayTaskRowSnapshot]
    let selectedTaskID: Int64?
    let showsCompletedTasks: Bool
    let setShowsCompletedTasks: (Bool) -> Void
    let toggleCompletion: (Int64) -> Void
    let selectTask: (ProjectBoardTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack(spacing: SuisuiSpacing.sm) {
                Label("Tasks", systemImage: "checklist")
                    .font(SuisuiTypography.sectionTitle)
                Text("\(tasks.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(localizedTaskCount(tasks.count))
                Spacer(minLength: 0)
                Toggle(
                    "Show Done",
                    isOn: Binding(get: { showsCompletedTasks }, set: setShowsCompletedTasks)
                )
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .accessibilityIdentifier("workflow-show-completed-toggle")
            }
            if tasks.isEmpty {
                Text("No tasks due today")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, SuisuiSpacing.sm)
            } else {
                taskRows
            }
        }
        .todayDashboardCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-task-list")
    }

    // One row shape at every width. Fixed table columns clipped long titles and
    // disagreed with the narrow layout about what a task looks like.
    private var taskRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(zip(tasks, rows)), id: \.0.id) { task, row in
                HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
                    completionButton(for: task)
                    Button { selectTask(task) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title)
                                .font(.body.weight(.medium))
                                .strikethrough(task.status == .done)
                                .lineLimit(2)
                            Text(detail(for: row))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(selectedTaskID == task.id ? localizedDisplay("Selected") : "")
                    exceptionMarks(for: task)
                }
                .padding(.vertical, SuisuiSpacing.sm)
                .padding(.horizontal, SuisuiSpacing.sm)
                .background(
                    selectedTaskID == task.id ? SuisuiBrand.soloBlue.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: SuisuiRadius.card)
                )
            }
        }
    }

    private func detail(for row: TodayTaskRowSnapshot) -> String {
        [row.projectTitle, row.priorityLabel, row.timeLabel ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
    }

    private func completionButton(for task: ProjectBoardTask) -> some View {
        Button { toggleCompletion(task.id) } label: {
            Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(localizedDisplay(task.status == .done ? "Mark incomplete" : "Mark complete"))
        .accessibilityIdentifier("workflow-task-completion-\(task.id)")
    }

    // The text already names priority and the checkbox already shows todo/done.
    // Marks are reserved for rows that differ from that baseline.
    @ViewBuilder
    private func exceptionMarks(for task: ProjectBoardTask) -> some View {
        if task.priority == .high {
            Image(systemName: "flag.fill")
                .foregroundStyle(Color(nsColor: .systemRed))
                .accessibilityHidden(true)
        }
        switch task.status {
        case .backlog, .planned, .done:
            EmptyView()
        case .inProgress, .blocked:
            Image(systemName: task.status.systemImage)
                .foregroundStyle(task.status.tint)
                .help(localizedDisplay(task.status.title))
                .accessibilityLabel(localizedDisplay(task.status.title))
        }
    }
}
