@testable import SuisuiCore
import XCTest

final class ProjectBoardCompactNavigationPresentationTests: XCTestCase {
    func testFixedDestinationsUseTheSameNamesAsTheWideList() {
        let expected: [(BoardRoute, String)] = [
            (.primary(.today), "Today"),
            (.primary(.inbox), "Inbox"),
            (.primary(.projects), "Projects"),
            (.primary(.review), "Pending Actions"),
            (.review(.completed), "Completed"),
            (.review(.automationActivity), "Automation Activity"),
            (.review(.assistantQueue), "Pending Actions"),
            (.review(.schedule), "Work"),
            (.settings, "Work"),
            (.voiceCommand, "Work"),
        ]
        for (route, name) in expected {
            XCTAssertEqual(
                ProjectBoardCompactNavigationPresentation.work(route: route, projects: [], smartLists: []),
                ProjectBoardCompactNavigationPresentation(label: .localized(name))
            )
        }
    }

    func testProjectsUsesExactVerbatimProjectTitleWhenFound() {
        let project = makeProject(id: 42, title: "  発売準備 🚀  ")

        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .project(42),
                projects: [project],
                smartLists: []
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .verbatim("  発売準備 🚀  ")
            )
        )
    }

    func testProjectsUsesLocalizedProjectNotFoundWhenProjectIsMissing() {
        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .project(404),
                projects: [makeProject(id: 42, title: "Launch")],
                smartLists: []
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .localized("Project Not Found")
            )
        )
    }

    func testProjectsUsesFirstProjectWhenIDsAreDuplicated() {
        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .project(42),
                projects: [
                    makeProject(id: 42, title: "First project"),
                    makeProject(id: 42, title: "Second project"),
                ],
                smartLists: []
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .verbatim("First project")
            )
        )
    }

    func testProjectsUsesLocalizedPresetSmartListName() {
        let preset = SmartList.presets[0]

        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .smartList(preset.id),
                projects: [],
                smartLists: [preset]
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .localized(preset.name)
            )
        )
    }

    func testProjectsUsesExactVerbatimCustomSmartListName() {
        let custom = SmartList(
            id: "custom-japanese",
            name: "  今週の最優先 🚀  ",
            criteria: SmartListCriteria()
        )

        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .smartList(custom.id),
                projects: [],
                smartLists: [custom]
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .verbatim("  今週の最優先 🚀  ")
            )
        )
    }

    func testProjectsUsesLocalizedSmartListNotFoundWhenSmartListIsMissing() {
        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .smartList("missing"),
                projects: [],
                smartLists: []
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .localized("Smart List Not Found")
            )
        )
    }

    func testProjectsUsesFirstSmartListWhenIDsAreDuplicated() {
        let smartLists = [
            SmartList(
                id: "duplicate",
                name: "First smart list",
                criteria: SmartListCriteria()
            ),
            SmartList(
                id: "duplicate",
                name: "Second smart list",
                criteria: SmartListCriteria()
            ),
        ]

        XCTAssertEqual(
            ProjectBoardCompactNavigationPresentation.work(
                route: .smartList("duplicate"),
                projects: [],
                smartLists: smartLists
            ),
            ProjectBoardCompactNavigationPresentation(
                label: .verbatim("First smart list")
            )
        )
    }

    private func makeProject(id: Int64, title: String) -> ProjectBoardProject {
        ProjectBoardProject(
            id: id,
            title: title,
            subtitle: "",
            columns: []
        )
    }
}
