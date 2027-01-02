import XCTest
@testable import Suisui
import SuisuiCore

@MainActor
final class ProjectBoardSceneCoordinatorTests: XCTestCase {
    func testClosingActiveSceneFallsBackToRemainingBoard() {
        let coordinator = ProjectBoardSceneCoordinator()
        let firstSceneID = UUID()
        let secondSceneID = UUID()

        coordinator.register(sceneID: firstSceneID)
        coordinator.register(sceneID: secondSceneID)
        coordinator.markActive(sceneID: secondSceneID)
        coordinator.unregister(sceneID: secondSceneID)

        XCTAssertEqual(coordinator.activeSceneID, firstSceneID)
    }

    func testKeyWindowObservedBeforeRegistrationBecomesActiveWhenRegistered() {
        let coordinator = ProjectBoardSceneCoordinator()
        let firstSceneID = UUID()
        let secondSceneID = UUID()

        coordinator.register(sceneID: firstSceneID)
        coordinator.markActive(sceneID: secondSceneID)
        coordinator.register(sceneID: secondSceneID)

        XCTAssertEqual(coordinator.activeSceneID, secondSceneID)
    }

    func testWindowShortcutGoesToTheActiveBoardAndOpensOneOnlyWhenNoneExists() {
        let coordinator = ProjectBoardSceneCoordinator()
        let sceneID = UUID()
        var deliveredSceneIDs: [UUID] = []
        var openedWindowCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .suisuiProjectBoardShortcutRequested,
            object: nil,
            queue: nil
        ) { notification in
            guard let request = notification.object as? ProjectBoardShortcutRequest,
                  case .toggleConversation = request.action else {
                return
            }
            MainActor.assumeIsolated { deliveredSceneIDs.append(request.sceneID) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        coordinator.requestShortcutOrOpenWindow(.toggleConversation) { openedWindowCount += 1 }
        XCTAssertEqual(openedWindowCount, 1)
        XCTAssertEqual(deliveredSceneIDs, [])

        coordinator.register(sceneID: UUID())
        coordinator.register(sceneID: sceneID)
        coordinator.markActive(sceneID: sceneID)
        coordinator.requestShortcutOrOpenWindow(.toggleConversation) { openedWindowCount += 1 }
        XCTAssertEqual(openedWindowCount, 1)
        XCTAssertEqual(deliveredSceneIDs, [sceneID])
    }

    func testNewTaskShortcutGoesOnlyToTheActiveBoard() {
        let coordinator = ProjectBoardSceneCoordinator()
        let activeSceneID = UUID()
        var deliveredSceneIDs: [UUID] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .suisuiProjectBoardShortcutRequested,
            object: nil,
            queue: nil
        ) { notification in
            guard let request = notification.object as? ProjectBoardShortcutRequest,
                  case .createTask = request.action else {
                return
            }
            MainActor.assumeIsolated { deliveredSceneIDs.append(request.sceneID) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        coordinator.register(sceneID: UUID())
        coordinator.register(sceneID: activeSceneID)
        coordinator.markActive(sceneID: activeSceneID)

        coordinator.requestShortcutOrOpenWindow(.createTask) {
            XCTFail("an open board must take the request itself")
        }

        XCTAssertEqual(deliveredSceneIDs, [activeSceneID])
    }

    func testRouteShortcutTargetsActiveBoardWithoutOpeningAnotherWindow() {
        let coordinator = ProjectBoardSceneCoordinator()
        let sceneID = UUID()
        let routeDelivered = expectation(description: "Route delivered to active board")
        var openedWindowCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .suisuiProjectBoardShortcutRequested,
            object: nil,
            queue: nil
        ) { notification in
            guard let request = notification.object as? ProjectBoardShortcutRequest,
                  case let .route(route) = request.action else {
                return
            }
            XCTAssertEqual(request.sceneID, sceneID)
            XCTAssertEqual(route, .voiceCommand)
            routeDelivered.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        coordinator.openInActiveSceneOrRequestNew(route: .settings) {
            openedWindowCount += 1
        }
        XCTAssertEqual(openedWindowCount, 1)
        coordinator.register(sceneID: sceneID)
        XCTAssertEqual(coordinator.consumeNext(for: sceneID)?.route, .settings)

        coordinator.openInActiveSceneOrRequestNew(route: .voiceCommand) {
            openedWindowCount += 1
        }
        XCTAssertEqual(openedWindowCount, 1)
        wait(for: [routeDelivered], timeout: 0)
    }

}
