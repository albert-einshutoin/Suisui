import Foundation
import Testing
@testable import SuisuiCore

@Suite("Project board flow")
struct ProjectBoardFlowTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func sections(_ tasks: [ProjectBoardTask]) throws -> [ProjectBoardFlowSection] {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 10, hour: 12)))
        return ProjectBoardFlowSection.sections(for: tasks, on: today, calendar: calendar)
    }

    private func task(
        _ id: Int64,
        _ status: ProjectTaskStatus,
        due: String? = nil,
        priority: ProjectTaskPriority = .medium
    ) -> ProjectBoardTask {
        ProjectBoardTask(
            id: id, projectID: 1, title: "Task \(id)", detail: "",
            status: status, priority: priority, dueAt: due
        )
    }

    @Test("Every section is present in attention order, even when empty")
    func emptyProjectKeepsAllSections() throws {
        #expect(try sections([]).map(\.kind) == [.attention, .inProgress, .next, .later, .done])
    }

    @Test("Each task lands in exactly one section", arguments: [
        (ProjectTaskStatus.blocked, nil, ProjectBoardFlowSection.Kind.attention),
        (.inProgress, nil, .inProgress),
        (.planned, nil, .next),
        (.backlog, nil, .later),
        (.done, nil, .done),
        (.backlog, "2026-07-09", .attention),
        (.inProgress, "2026-07-09", .attention),
        (.planned, "2026-07-10", .next),
        (.done, "2026-07-09", .done),
        (.planned, "not a date", .next),
    ] as [(ProjectTaskStatus, String?, ProjectBoardFlowSection.Kind)])
    func placement(status: ProjectTaskStatus, due: String?, expected: ProjectBoardFlowSection.Kind) throws {
        let placed = try sections([task(1, status, due: due)]).filter { !$0.items.isEmpty }
        #expect(placed.map(\.kind) == [expected])
        #expect(placed.first?.items.count == 1)
    }

    @Test("Attention items state every reason")
    func attentionReasons() throws {
        let items = try sections([
            task(1, .blocked), task(2, .planned, due: "2026-07-01"), task(3, .blocked, due: "2026-07-02"),
        ]).first?.items ?? []
        let reasons = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.reasons) })
        #expect(reasons == [1: [.blocked], 2: [.overdue], 3: [.blocked, .overdue]])
    }

    @Test("Sooner deadlines come first, then priority, then board order")
    func ordering() throws {
        let next = try sections([
            task(1, .planned), task(2, .planned, priority: .high), task(3, .planned, due: "2026-07-20"),
            task(4, .planned, due: "2026-07-12"), task(5, .planned),
        ]).first { $0.kind == .next }
        #expect(next?.items.map(\.id) == [4, 3, 2, 1, 5])
    }
}
