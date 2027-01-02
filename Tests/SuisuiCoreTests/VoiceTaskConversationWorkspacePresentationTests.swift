import XCTest
@testable import SuisuiCore

final class VoiceTaskConversationWorkspacePresentationTests: XCTestCase {
    private typealias Presentation = VoiceTaskConversationWorkspacePresentation

    func testAFreshConversationHasNoNotesNoCountsAndNoAttachedScope() {
        let fresh = Presentation()

        XCTAssertFalse(fresh.hasUnderstanding)
        XCTAssertTrue(fresh.closeout.isEmpty)
        XCTAssertTrue(fresh.scope.isGeneral)
    }

    /// What was taken as the target, or kept as a fact, is a guess the user has
    /// to be able to check, so either one alone brings the note back.
    func testAnyGuessAboutTheRequestIsShown() {
        let target = Presentation.ResolvedTarget(title: "Ship alpha", reason: "Named")
        let fact = Presentation.FactCandidate(preview: "Prefers mornings", stateLabel: "New", sourceLabel: "Voice")

        XCTAssertTrue(Presentation(resolvedTarget: target).hasUnderstanding)
        XCTAssertTrue(Presentation(factCandidates: [fact]).hasUnderstanding)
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
