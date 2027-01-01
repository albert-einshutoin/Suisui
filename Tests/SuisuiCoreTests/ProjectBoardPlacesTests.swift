@testable import SuisuiCore
import XCTest

final class ProjectBoardPlacesTests: XCTestCase {
    func testThereAreThreePlacesInTheOrderTheyAreShown() {
        XCTAssertEqual(ProjectBoardPlace.allCases, [.today, .schedule, .projects])
        XCTAssertEqual(
            ProjectBoardPlace.allCases.map(\.route),
            [.primary(.today), .review(.schedule), .primary(.projects)]
        )
    }

    func testEveryScreenBelongsToThePlaceItIsReachedFrom() {
        for place in ProjectBoardPlace.allCases {
            XCTAssertEqual(ProjectBoardPlace.containing(place.route), place)
        }
        for screen in ProjectBoardDeepScreen.allCases {
            XCTAssertEqual(ProjectBoardPlace.containing(screen.route), .today, screen.rawValue)
        }
        XCTAssertEqual(ProjectBoardPlace.containing(.project(42)), .projects)
        XCTAssertEqual(ProjectBoardPlace.containing(.smartList("urgent")), .projects)
        XCTAssertNil(ProjectBoardPlace.containing(.settings))
    }

    func testAPlaceHasNoBackButton() {
        for place in ProjectBoardPlace.allCases {
            XCTAssertNil(ProjectBoardTrail().destination(from: place.route))
        }
    }

    func testBackReturnsToTheScreenItWasOpenedFrom() {
        var trail = ProjectBoardTrail()
        trail.move(from: .primary(.projects), to: .project(1))
        trail.move(from: .project(1), to: .primary(.inbox))

        XCTAssertEqual(trail.destination(from: .primary(.inbox)), .project(1))
        trail.move(from: .primary(.inbox), to: .project(1))
        XCTAssertEqual(trail.destination(from: .project(1)), .primary(.projects))
    }

    func testBackNeverBouncesBetweenTwoScreens() {
        var trail = ProjectBoardTrail()
        trail.move(from: .primary(.today), to: .primary(.inbox))
        trail.move(from: .primary(.inbox), to: .review(.assistantQueue))
        // Opened again from the menu, not with Back.
        trail.move(from: .review(.assistantQueue), to: .primary(.inbox))

        XCTAssertEqual(trail.destination(from: .primary(.inbox)), .primary(.today))
    }

    func testAScreenOpenedDirectlyLeadsToItsOwnPlace() {
        let trail = ProjectBoardTrail()
        XCTAssertEqual(trail.destination(from: .project(42)), .primary(.projects))
        XCTAssertEqual(trail.destination(from: .review(.completed)), .primary(.today))
        XCTAssertEqual(trail.destination(from: .settings), .primary(.today))
    }

    func testVisitingAPlaceStartsOver() {
        var trail = ProjectBoardTrail()
        trail.move(from: .primary(.today), to: .primary(.inbox))
        trail.move(from: .primary(.inbox), to: .review(.schedule))
        XCTAssertEqual(trail, ProjectBoardTrail())
    }
}
