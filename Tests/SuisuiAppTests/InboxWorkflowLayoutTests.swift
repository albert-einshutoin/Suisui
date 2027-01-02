import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Renders the Inbox below a stand-in for the shared Work Hub bar. Source-string
/// checks cannot see one view drawing over another, so these measure pixels.
@MainActor
final class InboxWorkflowLayoutTests: XCTestCase {
    private let barHeight = 45
    private let height = 700

    func testSplitInboxHeaderStaysBelowSharedNavigationBar() throws {
        try assertHeaderClearsNavigationBar(width: 1_000)
    }

    func testStackedInboxHeaderStaysBelowSharedNavigationBar() throws {
        try assertHeaderClearsNavigationBar(width: 700)
    }

    func testSplitInboxColumnsStayInsideTheWindow() throws {
        // The shared entry field sits right below the desk, so a column running
        // past the bottom edge would be covered by it.
        let image = try renderInbox(width: 1_000, taskCount: 40)

        XCTAssertGreaterThanOrEqual(image.scrollAreas.count, 2, "the list and the choices each scroll")
        for area in image.scrollAreas {
            XCTAssertGreaterThan(area.visibleHeight, 300)
            XCTAssertLessThanOrEqual(area.frame.maxY, CGFloat(height) + 0.5)
            XCTAssertLessThanOrEqual(area.frame.maxX, 1_000 + 0.5)
        }
    }

    func testSplitInboxLongTaskListScrollsOnItsOwn() throws {
        let image = try renderInbox(width: 1_000, taskCount: 40)

        XCTAssertTrue(image.hasInk(x: listColumns, y: 200..<(height / 2)), "the list must be rendered")
        let list = try XCTUnwrap(image.scrollAreas.max { $0.contentHeight < $1.contentHeight })
        XCTAssertGreaterThan(list.contentHeight, 2_000, "all 40 rows must stay reachable")
        XCTAssertLessThan(list.visibleHeight, CGFloat(height), "the list must scroll inside the window")
    }

    func testSplitInboxShortTaskListKeepsItsCardAtContentHeight() throws {
        let image = try renderInbox(width: 1_000)

        XCTAssertTrue(image.hasInk(x: listColumns, y: 200..<(height / 2)), "the list must be rendered")
        XCTAssertFalse(
            image.hasInk(x: listColumns, y: (height / 2)..<height),
            "a short list must not stretch its card down the window"
        )
    }

    func testStackedInboxLongTaskListLeavesScrollingToThePage() throws {
        let image = try renderInbox(width: 700, taskCount: 40)
        let scrolling = image.scrollAreas.filter { $0.contentHeight > $0.visibleHeight + 1 }

        XCTAssertEqual(scrolling.count, 1, "the task list must not scroll separately inside the scrolling page")
        XCTAssertGreaterThan(try XCTUnwrap(scrolling.first).contentHeight, 2_000)
    }

    /// Columns inside the split list card, clear of its rounded corners and of the rail.
    private let listColumns = 40..<600

    private func assertHeaderClearsNavigationBar(
        width: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let image = try renderInbox(width: width)
        // Leave out the trailing edge, where a legacy scroller may be visible.
        let columns = 0..<(width - 20)

        XCTAssertTrue(
            image.hasInk(x: columns, y: (barHeight + 10)..<(barHeight + 70)),
            "the Inbox header must be rendered",
            file: file,
            line: line
        )
        XCTAssertFalse(
            image.hasInk(x: columns, y: 0..<(barHeight + 8)),
            "the Inbox header must not be drawn over, or cut off by, the shared bar",
            file: file,
            line: line
        )
    }

    private func renderInbox(width: Int, taskCount: Int = 1) throws -> RenderedImage {
        let connection = try SQLiteConnection(path: ":memory:")
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: CoreMigrations.current)
        let viewModel = ProjectBoardViewModel(
            store: SQLiteProjectBoardStore(connection: connection),
            inboxCaptureStore: SQLiteInboxCaptureStore(connection: connection)
        )
        viewModel.load()
        for number in 1...taskCount {
            XCTAssertNotNil(viewModel.createInboxTask(InboxTaskDraft(title: "Layout sample \(number)")))
        }

        let host = NSHostingView(
            rootView: VStack(spacing: 0) {
                Color.white.frame(height: CGFloat(barHeight))
                InboxWorkflowView(viewModel: viewModel)
            }
            .frame(width: CGFloat(width), height: CGFloat(height))
            .background(Color.white)
            .environment(\.colorScheme, .light)
            // The board window publishes this width in the running app.
            .environment(\.cockpitAuthoritativeContentWidth, Double(width))
        )
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        // An unordered window gives SwiftUI a real layout pass without
        // showing anything on, or taking focus from, the user's desktop.
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        bitmap.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return RenderedImage(bitmap: bitmap, scrollAreas: scrollAreas(in: host))
    }

    private func scrollAreas(in view: NSView) -> [ScrollArea] {
        var areas = view.subviews.flatMap { scrollAreas(in: $0) }
        if let scrollView = view as? NSScrollView {
            areas.append(ScrollArea(
                frame: scrollView.convert(scrollView.bounds, to: nil).flipped(inHeight: CGFloat(height)),
                visibleHeight: scrollView.contentView.bounds.height,
                contentHeight: scrollView.documentView?.frame.height ?? 0
            ))
        }
        return areas
    }
}

private struct ScrollArea {
    /// Top-left origin, like the pixel checks.
    let frame: CGRect
    let visibleHeight: CGFloat
    let contentHeight: CGFloat
}

private extension CGRect {
    func flipped(inHeight height: CGFloat) -> CGRect {
        CGRect(x: minX, y: height - maxY, width: width, height: self.height)
    }
}

private struct RenderedImage {
    let bitmap: NSBitmapImageRep
    let scrollAreas: [ScrollArea]

    /// True when any pixel (top-left origin) differs visibly from the white backdrop.
    func hasInk(x: Range<Int>, y: Range<Int>) -> Bool {
        y.contains { row in
            x.contains { column in
                guard let color = bitmap.colorAt(x: column, y: row) else { return false }
                return min(color.redComponent, color.greenComponent, color.blueComponent) < 0.95
            }
        }
    }
}
