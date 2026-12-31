import AppKit
import SuisuiCore
import SwiftUI
import Testing
@testable import Suisui

@MainActor
@Suite("Project task flow view")
struct ProjectTaskFlowViewTests {
    @Test("Later and Done start collapsed while every section header stays visible")
    func quietSectionsStartCollapsed() throws {
        let tasks = [ProjectTaskStatus.blocked, .inProgress, .planned, .backlog, .done].enumerated().map {
            ProjectBoardTask(
                id: Int64($0.offset + 1), projectID: 1, title: "Task \($0.offset + 1)", detail: "",
                status: $0.element, priority: .medium, dueAt: nil
            )
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: ProjectTaskFlow(tasks: tasks, selectedTaskID: .constant(nil), onOpenTaskInspector: { _ in })
        )
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        let table = try #require(Self.table(in: window.contentView))
        // Five headers plus the blocked, in-progress and planned tasks.
        #expect(table.numberOfRows == 8)
    }

    private static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { Self.table(in: $0) }.first
    }
}
