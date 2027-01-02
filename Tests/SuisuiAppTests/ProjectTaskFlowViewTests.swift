import AppKit
import SuisuiCore
import SwiftUI
import Testing
@testable import Suisui

@MainActor
@Suite("Project task flow view")
struct ProjectTaskFlowViewTests {
    @Test("Later and Done start collapsed while every section header stays visible")
    func quietSectionsStartCollapsed() {
        let desk = layOut([.blocked, .inProgress, .planned, .backlog, .done])

        for kind in ["attention", "inProgress", "next", "later", "done"] {
            #expect(desk.contains("project-task-flow-section-\(kind)"), "\(kind) lost its header")
        }
        for visible in 1...3 {
            #expect(desk.contains("task-flow-open-details-\(visible)"))
        }
        for collapsed in 4...5 {
            #expect(!desk.contains("task-flow-open-details-\(collapsed)"))
        }
    }

    @Test("A group without tasks takes no room")
    func emptyGroupsStayAway() {
        let desk = layOut([.planned])

        #expect(desk.contains("project-task-flow-section-next"))
        for kind in ["attention", "inProgress", "later", "done"] {
            #expect(!desk.contains("project-task-flow-section-\(kind)"))
        }
    }

    /// The identifiers the flow really lays out for one task per status.
    private func layOut(_ statuses: [ProjectTaskStatus]) -> Set<String> {
        let tasks = statuses.enumerated().map {
            ProjectBoardTask(
                id: Int64($0.offset + 1), projectID: 1, title: "Task \($0.offset + 1)", detail: "",
                status: $0.element, priority: .medium, dueAt: nil
            )
        }
        let host = NSHostingView(
            rootView: ProjectTaskFlow(
                tasks: tasks,
                selectedTaskID: nil,
                onToggleCompletion: { _ in },
                onOpenTaskInspector: { _ in }
            )
        )
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 900)
        return Set(LaidOutDesk(hosting: host).elements.map(\.identifier))
    }
}
