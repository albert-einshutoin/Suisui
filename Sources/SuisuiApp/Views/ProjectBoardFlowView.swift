import SuisuiCore
import SwiftUI

/// Shows one project's tasks in the order a person should look at them.
/// Approvals stay in Pending Actions, so this view offers no approve or run action.
struct ProjectTaskFlow: View {
    let tasks: [ProjectBoardTask]
    @Binding var selectedTaskID: Int64?
    let onOpenTaskInspector: (Int64) -> Void

    // Later and Done start collapsed; their counts stay visible in the header.
    @State private var expandedKinds: Set<ProjectBoardFlowSection.Kind> = [.attention, .inProgress, .next]

    var body: some View {
        List(selection: $selectedTaskID) {
            ForEach(ProjectBoardFlowSection.sections(for: tasks, on: Date())) { section in
                if section.items.isEmpty {
                    header(section)
                } else {
                    DisclosureGroup(isExpanded: isExpanded(section.kind)) {
                        ForEach(section.items) { item in
                            row(item, in: section.kind)
                                .tag(item.id)
                        }
                    } label: {
                        header(section)
                    }
                }
            }
        }
        .listStyle(.inset)
        .accessibilityIdentifier("project-task-flow")
        .accessibilityLabel("Project task flow")
        .accessibilityHint("Groups the selected project's tasks by what needs attention first.")
    }

    private func header(_ section: ProjectBoardFlowSection) -> some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Label(section.kind.title, systemImage: section.kind.systemImage)
                .font(.headline)
            Text(verbatim: "\(section.items.count)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(localizedTaskCount(section.items.count))
        }
        .foregroundStyle(section.items.isEmpty ? .secondary : .primary)
        .padding(.vertical, SuisuiSpacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-task-flow-section-\(section.kind.rawValue)")
    }

    private func row(_ item: ProjectBoardFlowSection.Item, in kind: ProjectBoardFlowSection.Kind) -> some View {
        HStack(spacing: SuisuiSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.task.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(item.task.title)
                HStack(spacing: SuisuiSpacing.sm) {
                    ForEach(item.reasons, id: \.self) { reason in
                        Label(reason.title, systemImage: reason.systemImage)
                            .foregroundStyle(.orange)
                    }
                    // An overdue task leaves its own section, so name the status it came from.
                    if kind == .attention, item.task.status != .blocked {
                        Text(LocalizedStringKey(item.task.status.title))
                    }
                    if let due = localizedTaskDueLabel(item.task) {
                        Label(due, systemImage: "calendar")
                    }
                    if item.task.priority == .high {
                        Label(LocalizedStringKey(item.task.priority.label), systemImage: "flag")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: SuisuiSpacing.sm)
            Button {
                onOpenTaskInspector(item.id)
            } label: {
                Label("Open Details", systemImage: "info.circle")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Open task details")
            .accessibilityIdentifier("task-flow-open-details-\(item.id)")
            .accessibilityLabel("Open details for \(item.task.title)")
            .accessibilityHint("Opens the selected task in the inspector.")
        }
        .padding(.vertical, 2)
    }

    private func isExpanded(_ kind: ProjectBoardFlowSection.Kind) -> Binding<Bool> {
        Binding(
            get: { expandedKinds.contains(kind) },
            set: { isExpanded in
                if isExpanded {
                    expandedKinds.insert(kind)
                } else {
                    expandedKinds.remove(kind)
                }
            }
        )
    }
}

private extension ProjectBoardFlowSection.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .attention: "Needs Attention"
        case .inProgress: "In Progress"
        case .next: "Next"
        case .later: "Later"
        case .done: "Done"
        }
    }

    var systemImage: String {
        switch self {
        case .attention: "exclamationmark.circle"
        case .inProgress: ProjectTaskStatus.inProgress.systemImage
        case .next: ProjectTaskStatus.planned.systemImage
        case .later: ProjectTaskStatus.backlog.systemImage
        case .done: ProjectTaskStatus.done.systemImage
        }
    }
}

private extension ProjectBoardFlowSection.AttentionReason {
    var title: LocalizedStringKey {
        switch self {
        case .blocked: "Blocked"
        case .overdue: "Overdue"
        }
    }

    var systemImage: String {
        switch self {
        case .blocked: ProjectTaskStatus.blocked.systemImage
        case .overdue: "clock.badge.exclamationmark"
        }
    }
}
