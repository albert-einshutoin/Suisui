import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Compares the frames of what the week desk really lays out. Hour rows and the
/// blocks drawn over them are positioned by separate code, so only a layout pass
/// can prove that an 11:00 block sits on the 11:00 row.
@MainActor
final class ScheduleWeekAlignmentTests: XCTestCase {
    private let environment = [
        VisualEvidenceRuntimeContext.referenceInstantEnvironmentKey: "2026-07-10T12:00:00Z",
        VisualEvidenceRuntimeContext.timeZoneEnvironmentKey: "UTC",
        VisualEvidenceRuntimeContext.localeEnvironmentKey: "en-US",
    ]

    override func setUp() async throws {
        for (key, value) in environment { setenv(key, value, 1) }
        // Persistent scrollbars take their width out of the hour grid only, so
        // they are the harder case for lining columns up with the day headers.
        UserDefaults.standard.setVolatileDomain(
            ["AppleShowScrollBars": "Always"],
            forName: UserDefaults.argumentDomain
        )
    }

    override func tearDown() async throws {
        for key in environment.keys { unsetenv(key) }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
    }

    func testTimedBlockSitsOnItsOwnHourRow() throws {
        let desk = try renderDesk()
        let noon = try desk.frame("", labelled: hourLabel(12))
        let onePM = try desk.frame("", labelled: hourLabel(13))
        let block = try desk.frame("schedule-week-block-", labelled: "Timed sample")

        XCTAssertEqual(onePM.minY - noon.minY, 52, accuracy: 0.5, "rows must keep the height blocks are placed with")
        XCTAssertEqual(block.minY, onePM.minY, accuracy: 6, "a 13:00 block must start on the 13:00 row")
    }

    func testTimedBlockIsCentredUnderItsOwnDayHeader() throws {
        let desk = try renderDesk()
        let header = try desk.frame("schedule-mini-calendar-day-2026-07-09")
        let block = try desk.frame("schedule-week-block-", labelled: "Timed sample")

        XCTAssertEqual(block.midX, header.midX, accuracy: 1.5)
    }

    func testAllDayRowStaysAsTallAsItsContent() throws {
        let desk = try renderDesk()
        let row = try desk.frame("schedule-week-time-axis-all-day-slot-2026-07-10")
        XCTAssertLessThanOrEqual(row.height, 44, "one all-day item must not stretch the row")
    }

    /// The desk words its hours in the app language, which a test run inherits.
    private func hourLabel(_ hour: Int) throws -> String {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-07-10T\(hour):00:00Z"))
        let formatter = DateFormatter()
        formatter.locale = localizedDisplayLocale()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter.string(from: date)
    }

    private func renderDesk() throws -> LaidOutDesk {
        let connection = try SQLiteConnection(path: ":memory:")
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: CoreMigrations.current)
        let viewModel = ProjectBoardViewModel(store: SQLiteProjectBoardStore(connection: connection))
        viewModel.load()
        let project = try XCTUnwrap(viewModel.createProject(title: "Layout sample"))
        XCTAssertNotNil(viewModel.createTask(
            title: "Timed sample", projectID: project.id, status: .planned, dueAt: "2026-07-09T13:00:00Z"
        ))
        XCTAssertNotNil(viewModel.createTask(
            title: "Date-only sample", projectID: project.id, status: .planned, dueAt: "2026-07-10"
        ))

        let host = NSHostingView(
            rootView: ScheduleWorkflowView(viewModel: viewModel)
                .frame(width: 776, height: 900)
                .environment(\.cockpitAuthoritativeContentWidth, 776.0)
        )
        host.frame = NSRect(x: 0, y: 0, width: 776, height: 900)
        return LaidOutDesk(hosting: host)
    }
}
