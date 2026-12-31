import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Hosts the Work list in an unshown window. Source-string checks cannot tell
/// whether a disclosure row still selects its own destination.
@MainActor
final class WorkHubNavigationTests: XCTestCase {
    private final class RouteBox: ObservableObject {
        @Published var route: BoardRoute
        init(_ route: BoardRoute) { self.route = route }
    }

    private struct Harness: View {
        @ObservedObject var box: RouteBox
        let projects: [ProjectBoardProject]

        var body: some View {
            ProjectBoardWorkHubView(
                route: $box.route,
                projects: projects,
                smartLists: SmartList.presets,
                assistantQueueCount: 2,
                showsArchivedProjects: false,
                onCreateProject: {},
                onToggleArchivedProjects: {},
                onMoveDroppedTasks: { _, _ in false },
                onCreateSmartList: {},
                onDeleteSmartList: { _ in }
            ) {
                Color.clear
            }
        }
    }

    private let projects = (1...3).map {
        ProjectBoardProject(id: Int64($0), title: "Project \($0)", subtitle: "", columns: [])
    }

    func testProjectsStayCollapsedUntilTheyAreVisited() throws {
        let box = RouteBox(.primary(.today))
        let window = host(box)
        let table = try XCTUnwrap(table(in: window))
        let collapsedRows = table.numberOfRows

        box.route = .primary(.projects)
        settle(window)

        XCTAssertGreaterThanOrEqual(table.numberOfRows, collapsedRows + projects.count)
    }

    func testEveryWorkRowAndProjectRowSelectsItsOwnRoute() throws {
        let box = RouteBox(.primary(.projects))
        let window = host(box)
        let table = try XCTUnwrap(table(in: window))
        var visited: Set<BoardRoute> = []

        for row in 0..<table.numberOfRows
        where table.delegate?.tableView?(table, shouldSelectRow: row) ?? true {
            table.selectRowIndexes([row], byExtendingSelection: false)
            settle(window)
            visited.insert(box.route)
        }

        let expected: [BoardRoute] = [
            .primary(.today), .primary(.inbox), .primary(.projects), .review(.completed),
            .review(.assistantQueue), .review(.automationActivity),
            .project(1), .project(2), .project(3),
        ]
        for route in expected {
            XCTAssertTrue(visited.contains(route), "\(route) is not selectable")
        }
    }

    private func host(_ box: RouteBox) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_300, height: 900),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(box: box, projects: projects))
        settle(window)
        return window
    }

    private func settle(_ window: NSWindow) {
        for _ in 0..<4 {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func table(in window: NSWindow) -> NSTableView? {
        func find(_ view: NSView) -> NSTableView? {
            (view as? NSTableView) ?? view.subviews.lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }
}
