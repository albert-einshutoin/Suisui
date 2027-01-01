@testable import SuisuiCore
import XCTest

final class ProjectBoardSidebarPresentationTests: XCTestCase {
    func testEveryDestinationIsOneStepAwayInProductFlowOrder() {
        XCTAssertEqual(
            ProjectBoardSidebarPresentation.items,
            [
                .init(id: .secretary, title: "Secretary", systemImage: "person.crop.circle", route: .voiceCommand),
                .init(id: .today, title: "Today", systemImage: "sun.max", route: .primary(.today)),
                .init(id: .inbox, title: "Inbox", systemImage: "tray", route: .primary(.inbox)),
                .init(id: .schedule, title: "Schedule", systemImage: "calendar", route: .review(.schedule)),
                .init(id: .pendingActions, title: "Pending Actions", systemImage: "checkmark.shield", route: .review(.assistantQueue)),
                .init(id: .completed, title: "Completed", systemImage: "checkmark.circle", route: .review(.completed)),
            ]
        )
    }

    func testShortcutsFollowTheVisibleOrderAndFitTheNumberKeys() {
        XCTAssertEqual(
            ProjectBoardSidebarPresentation.shortcutItems.map(\.id),
            [.secretary, .today, .inbox, .schedule, .pendingActions, .completed, .projects]
        )
        XCTAssertLessThanOrEqual(ProjectBoardSidebarPresentation.shortcutItems.count, 9)
    }

    func testEveryRowSelectsItself() {
        for item in ProjectBoardSidebarPresentation.shortcutItems {
            XCTAssertEqual(ProjectBoardSidebarPresentation.selectedRoute(for: item.route), item.route)
        }
        XCTAssertEqual(ProjectBoardSidebarPresentation.selectedRoute(for: .project(42)), .project(42))
        XCTAssertEqual(ProjectBoardSidebarPresentation.selectedRoute(for: .smartList("urgent")), .smartList("urgent"))
    }

    func testRoutesWithoutTheirOwnRowSelectTheRowTheyAreOpenedFrom() {
        XCTAssertEqual(ProjectBoardSidebarPresentation.selectedRoute(for: .primary(.review)), .review(.assistantQueue))
        XCTAssertEqual(ProjectBoardSidebarPresentation.selectedRoute(for: .review(.automationActivity)), .review(.assistantQueue))
        XCTAssertNil(ProjectBoardSidebarPresentation.selectedRoute(for: .settings))
    }
}
