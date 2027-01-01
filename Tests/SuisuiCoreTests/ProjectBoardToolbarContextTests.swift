import SuisuiCore
import XCTest

final class ProjectBoardToolbarContextTests: XCTestCase {
    func testDetailsToggleRequiresASelection() {
        XCTAssertFalse(ProjectBoardToolbarContext.project.showsInspectorToggle)
        XCTAssertTrue(
            ProjectBoardToolbarContext(
                routeKind: .project,
                isDeveloperModeEnabled: false,
                hasInspectorSelection: true
            ).showsInspectorToggle
        )
    }

    func testDeveloperTerminalRequiresDeveloperProjectContext() {
        XCTAssertTrue(ProjectBoardToolbarContext.developerProject.showsDeveloperTerminal)
        XCTAssertFalse(ProjectBoardToolbarContext.project.showsDeveloperTerminal)
        for routeKind in [ProjectBoardToolbarContext.RouteKind.today, .review] {
            XCTAssertFalse(
                ProjectBoardToolbarContext(
                    routeKind: routeKind,
                    isDeveloperModeEnabled: true,
                    hasInspectorSelection: false
                ).showsDeveloperTerminal
            )
        }
    }
}
