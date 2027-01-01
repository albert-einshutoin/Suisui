import SuisuiCore
import SwiftUI

/// Shows one project's tasks in the order a person should look at them.
/// Approvals stay in Pending Actions, so this view offers no approve or run action.
struct ProjectTaskFlow: View {
    let tasks: [ProjectBoardTask]
    let selectedTaskID: Int64?
    let onToggleCompletion: (Int64) -> Void
    let onOpenTaskInspector: (Int64) -> Void

    // Later and Done start collapsed; their counts stay visible in the header.
    @State private var expandedKinds: Set<ProjectBoardFlowSection.Kind> = [.attention, .inProgress, .next]

    /// An empty group has nothing to act on, so only groups with work appear.
    private var sections: [ProjectBoardFlowSection] {
        ProjectBoardFlowSection
            .sections(for: tasks, on: VisualEvidenceRuntimeContext.referenceDate())
            .filter { !$0.items.isEmpty }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                if sections.isEmpty {
                    Text("No tasks")
                        .font(SuisuiTypography.body)
                        .foregroundStyle(.secondary)
                        .soloCard()
                }
                ForEach(sections) { section in
                    DisclosureGroup(isExpanded: isExpanded(section.kind)) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(section.items) { item in
                                row(item, in: section.kind)
                            }
                        }
                        .padding(.top, SuisuiSpacing.sm)
                    } label: {
                        header(section)
                    }
                    .soloCard()
                }
            }
            .padding(.bottom, SuisuiSpacing.xl)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-task-flow")
        .accessibilityLabel("Project task flow")
        .accessibilityHint("Groups the selected project's tasks by what needs attention first.")
    }

    private func header(_ section: ProjectBoardFlowSection) -> some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Text(section.kind.title)
                .font(SuisuiTypography.sectionTitle)
            Text(verbatim: "\(section.items.count)")
                .font(SuisuiTypography.metadata.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(localizedTaskCount(section.items.count))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-task-flow-section-\(section.kind.rawValue)")
    }

    private func row(_ item: ProjectBoardFlowSection.Item, in kind: ProjectBoardFlowSection.Kind) -> some View {
        ProjectBoardTaskRow(
            task: item.task,
            note: kind == .attention ? item.reasons.map(\.title).joined(separator: " · ") : nil,
            isSelected: selectedTaskID == item.id,
            openIdentifier: "task-flow-open-details-\(item.id)",
            onToggleCompletion: { onToggleCompletion(item.id) },
            onOpen: { onOpenTaskInspector(item.id) }
        )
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
}

private extension ProjectBoardFlowSection.AttentionReason {
    var title: String {
        switch self {
        case .blocked: localizedDisplay("Blocked")
        case .overdue: localizedDisplay("Overdue")
        }
    }
}
