import XCTest
@testable import SuisuiCore

final class VoiceTaskConversationWorkspacePresentationTests: XCTestCase {
    private typealias Presentation = VoiceTaskConversationWorkspacePresentation

    func testFreshSecretaryHasNoSidePanelNoCountsAndNoAttachedScope() {
        let fresh = Presentation()

        XCTAssertFalse(fresh.hasUnderstanding)
        XCTAssertTrue(fresh.closeout.isEmpty)
        XCTAssertTrue(fresh.scope.isGeneral)
    }

    /// A proposal or a queue handoff is what the user must review, so either
    /// one alone has to bring the panel back.
    func testAnythingToReviewBringsThePanelBack() {
        let target = Presentation.ResolvedTarget(title: "Ship alpha", reason: "Named")
        let proposal = Presentation.Proposal(summary: "Move", actionTitles: [], requiresApproval: true)
        let fact = Presentation.FactCandidate(preview: "Prefers mornings", stateLabel: "New", sourceLabel: "Voice")
        let handoff = Presentation.QueueHandoff(itemID: "1", stateLabel: "Waiting", summary: "Move")

        XCTAssertTrue(Presentation(resolvedTarget: target).hasUnderstanding)
        XCTAssertTrue(Presentation(proposal: proposal).hasUnderstanding)
        XCTAssertTrue(Presentation(factCandidates: [fact]).hasUnderstanding)
        XCTAssertTrue(Presentation(queueHandoff: handoff).hasUnderstanding)
    }

    func testAnySingleCountKeepsTheCloseoutVisible() {
        XCTAssertFalse(Presentation.Closeout(createdCount: 1).isEmpty)
        XCTAssertFalse(Presentation.Closeout(changedCount: 1).isEmpty)
        XCTAssertFalse(Presentation.Closeout(pendingCount: 1).isEmpty)
        XCTAssertFalse(Presentation.Closeout(unresolvedCount: 1).isEmpty)
    }

    func testAttachedProjectOrTaskKeepsItsOwnTitle() {
        XCTAssertFalse(Presentation.Scope(projectName: "Alpha").isGeneral)
        XCTAssertFalse(Presentation.Scope(taskName: "Ship").isGeneral)
    }
}
