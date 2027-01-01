import XCTest
@testable import SuisuiCore

final class TodayDayFlowTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    func testOffersOnlyTheTimeThatIsStillAhead() {
        let flow = makeFlow(
            blocks: [block(1, from: 8, to: 9), block(2, from: 14, to: 15)],
            events: [event("lunch", from: 12, to: 13)]
        )

        XCTAssertEqual(flow.rows, [
            .task(block(1, from: 8, to: 9)),
            .now(at(10)),
            .free(from: at(10), to: at(12)),
            .event(event("lunch", from: 12, to: 13)),
            .free(from: at(13), to: at(14)),
            .task(block(2, from: 14, to: 15)),
        ])
        XCTAssertEqual(flow.taskIDs, [1, 2])
        XCTAssertTrue(TodayDayFlow.isPast(flow.rows[0], at: at(10)))
        XCTAssertFalse(TodayDayFlow.isPast(flow.rows[3], at: at(10)))
    }

    func testABreatherIsNotOfferedAsFreeTime() {
        let short = makeFlow(blocks: [block(1, from: 10, minute: 29, to: 11)])
        XCTAssertFalse(short.rows.contains { if case .free = $0 { true } else { false } })

        let usable = makeFlow(blocks: [block(1, from: 10, minute: 30, to: 11)])
        XCTAssertTrue(usable.rows.contains(.free(from: at(10), to: at(10, 30))))
    }

    func testSomethingHappeningNowComesBeforeTheCurrentMoment() {
        let flow = makeFlow(blocks: [block(1, from: 9, to: 11), block(2, from: 11, to: 12)])

        XCTAssertEqual(flow.rows.map(\.id), ["task-block-1", "now", "task-block-2"])
    }

    func testAnEventThatDoesNotHoldTimeLeavesTheTimeFree() {
        let flow = makeFlow(
            blocks: [block(1, from: 14, to: 15)],
            events: [event("reminder", from: 11, to: 14, blocksAvailability: false)]
        )

        XCTAssertTrue(flow.rows.contains(.free(from: at(10), to: at(14))))
    }

    func testAnEmptyDayHasNothingToShowAndAFinishedDayEndsWithNow() {
        let empty = makeFlow()
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertFalse(empty.hasCommitments)

        let finished = makeFlow(blocks: [block(1, from: 8, to: 9)])
        XCTAssertEqual(finished.rows.map(\.id), ["task-block-1", "now"])
        XCTAssertTrue(finished.hasCommitments)
    }

    func testWorkOnAnotherDayAndWorkWithoutATimeAreLeftOut() {
        let tomorrow = block(1, from: 34, to: 35)
        let untimed = WeeklyScheduleBlock(
            id: "untimed", dayKey: "2026-07-07", task: task(2), projectTitle: "Launch", source: .dueTask,
            startAt: nil, endAt: nil, timeLabel: ""
        )

        XCTAssertTrue(makeFlow(blocks: [tomorrow, untimed]).rows.isEmpty)
    }

    /// Providers send all-day events as calendar days, with the last day
    /// excluded. Instants would move them by a day across time zones.
    func testAllDayEventsFollowTheProvidersCalendarDays() {
        func allDay(_ first: String?, _ end: String?) -> ExternalScheduleEvent {
            // The instants deliberately say another day.
            ExternalScheduleEvent(
                id: "trip", title: "Trip", startAt: at(-60), endAt: at(-36), isAllDay: true,
                allDayStartDateKey: first, allDayEndDateKey: end
            )
        }

        XCTAssertEqual(makeFlow(events: [allDay("2026-07-06", "2026-07-08")]).allDayEvents.count, 1)
        XCTAssertTrue(makeFlow(events: [allDay("2026-07-06", "2026-07-07")]).allDayEvents.isEmpty)
        XCTAssertTrue(makeFlow(events: [allDay("2026-07-08", "2026-07-09")]).allDayEvents.isEmpty)
        XCTAssertTrue(makeFlow(events: [allDay(nil, nil)]).allDayEvents.isEmpty)
        XCTAssertTrue(makeFlow(events: [allDay("2026-07-07", "2026-07-08")]).hasCommitments)
    }

    // MARK: - Fixtures

    /// 2026-07-07 in Tokyo, seen at 10:00.
    private func makeFlow(
        blocks: [WeeklyScheduleBlock] = [], events: [ExternalScheduleEvent] = []
    ) -> TodayDayFlow {
        TodayDayFlow(blocks: blocks, events: events, now: at(10), calendar: calendar)
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 7, day: 7))!
        return midnight.addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60))
    }

    private func task(_ id: Int64) -> ProjectBoardTask {
        ProjectBoardTask(
            id: id, projectID: 1, title: "Task \(id)", detail: "", status: .planned, priority: .medium, dueAt: nil
        )
    }

    private func block(_ id: Int64, from start: Int, minute: Int = 0, to end: Int) -> WeeklyScheduleBlock {
        WeeklyScheduleBlock(
            id: "block-\(id)", dayKey: "2026-07-07", task: task(id), projectTitle: "Launch", source: .scheduleDraft,
            startAt: at(start, minute), endAt: at(end), timeLabel: ""
        )
    }

    private func event(
        _ id: String, from start: Int, to end: Int, blocksAvailability: Bool = true
    ) -> ExternalScheduleEvent {
        ExternalScheduleEvent(
            id: id, title: id, startAt: at(start), endAt: at(end), isAllDay: false,
            blocksAvailability: blocksAvailability
        )
    }
}
