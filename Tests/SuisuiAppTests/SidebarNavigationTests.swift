import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Hosts the sidebar in an unshown window. Source-string checks cannot tell
/// whether a row really selects its own destination.
@MainActor
final class SidebarNavigationTests: XCTestCase {
    private final class RouteBox: ObservableObject {
        @Published var route: BoardRoute
        @Published var showsArchivedProjects = false
        init(_ route: BoardRoute) { self.route = route }
    }

    private struct Harness: View {
        @ObservedObject var box: RouteBox
        let projects: [ProjectBoardProject]
        let defaults: UserDefaults

        var body: some View {
            ProjectBoardSidebarView(
                route: $box.route,
                counts: ProjectBoardSidebarCounts(inbox: 3, needsAttention: 2),
                projects: projects,
                smartLists: SmartList.presets,
                showsArchivedProjects: box.showsArchivedProjects,
                onOpenSearch: {},
                onAddTask: {},
                onCreateProject: {},
                onSetShowsArchivedProjects: { box.showsArchivedProjects = $0 },
                onMoveDroppedTasks: { _, _ in false },
                onCreateSmartList: {},
                onDeleteSmartList: { _ in }
            )
            .defaultAppStorage(defaults)
        }
    }

    private let projects = (1...3).map {
        ProjectBoardProject(id: Int64($0), title: "Project \($0)", subtitle: "", columns: [])
    }
    private let suiteName = "SidebarNavigationTests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSmartListsStayCollapsedUntilOneIsVisited() throws {
        let box = RouteBox(.primary(.today))
        let window = host(box)
        let table = try XCTUnwrap(table(in: window))
        let collapsedRows = table.numberOfRows

        box.route = .smartList(SmartList.presets[0].id)
        settle(window)

        XCTAssertEqual(table.numberOfRows, collapsedRows + SmartList.presets.count)
    }

    func testEveryRowSelectsItsOwnRoute() throws {
        let box = RouteBox(.smartList(SmartList.presets[0].id))
        let window = host(box)
        let table = try XCTUnwrap(table(in: window))
        var visited: Set<BoardRoute> = []

        for row in 0..<table.numberOfRows
        where table.delegate?.tableView?(table, shouldSelectRow: row) ?? true {
            table.selectRowIndexes([row], byExtendingSelection: false)
            settle(window)
            visited.insert(box.route)
        }

        let expected = ProjectBoardSidebarPresentation.shortcutItems.map(\.route)
            + projects.map { .project($0.id) }
            + SmartList.presets.map { .smartList($0.id) }
        for route in expected {
            XCTAssertTrue(visited.contains(route), "\(route) is not selectable")
        }
    }

    private func host(_ box: RouteBox) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 900),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(box: box, projects: projects, defaults: defaults))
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
