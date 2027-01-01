import XCTest
@testable import SuisuiCore

final class TodayDecisionDeckTests: XCTestCase {
    func testAsksAboutOutsideEffectsThenMissedWorkThenNewNotes() {
        let deck = TodayDecisionDeck(
            approvals: [approval("send")], missed: [missed(1)], inbox: [task(2)]
        )

        XCTAssertEqual(deck.cards.map(\.id), ["approval-send", "missed-1", "inbox-2"])
        XCTAssertEqual(deck.count, 3)
        XCTAssertEqual(deck.taskIDs, [1, 2])
        XCTAssertTrue(deck.containsMissedWork)
    }

    func testAskingForMissedWorkByNameBringsItForward() {
        let deck = TodayDecisionDeck(
            approvals: [approval("send")], missed: [missed(1)], inbox: [task(2)], leadsWithMissedWork: true
        )

        XCTAssertEqual(deck.cards.map(\.id), ["missed-1", "approval-send", "inbox-2"])
    }

    func testNeverAsksAboutTheSameTaskTwice() {
        let deck = TodayDecisionDeck(
            approvals: [], missed: [missed(1), missed(3)], inbox: [task(1), task(2), task(4)], nextUpTaskID: 3
        )
        XCTAssertEqual(deck.cards.map(\.id), ["missed-1", "inbox-2", "inbox-4"])

        let inboxIsNextUp = TodayDecisionDeck(approvals: [], missed: [], inbox: [task(2), task(4)], nextUpTaskID: 4)
        XCTAssertEqual(inboxIsNextUp.cards.map(\.id), ["inbox-2"])
    }

    /// "Keep as a task" leaves a task without a date. If that counted as missed,
    /// the answer would bring the same question straight back.
    func testWorkThatMerelyHasNoDateIsNotAQuestion() {
        for reason in MissedTaskReviewReason.allCases {
            let deck = TodayDecisionDeck(approvals: [], missed: [missed(1, reasons: [reason])], inbox: [])
            XCTAssertEqual(!deck.isEmpty, [.overdue, .blocked, .stale].contains(reason), "\(reason)")
        }
    }

    func testSkippedQuestionsGoToTheBackInTheOrderTheyWereSkippedAndStayCounted() {
        let deck = TodayDecisionDeck(
            approvals: [approval("send")], missed: [missed(1)], inbox: [task(2)],
            skipped: ["missed-1", "approval-send", "inbox-99"]
        )

        XCTAssertEqual(deck.cards.map(\.id), ["inbox-2", "missed-1", "approval-send"])
        XCTAssertEqual(deck.count, 3)
    }

    func testSkippingEverythingStartsOverInsteadOfHidingTheQuestions() {
        let deck = TodayDecisionDeck(
            approvals: [], missed: [], inbox: [task(1), task(2)], skipped: ["inbox-1", "inbox-2", "inbox-1"]
        )

        XCTAssertEqual(deck.cards.map(\.id), ["inbox-2", "inbox-1"])
    }

    private func task(_ id: Int64) -> ProjectBoardTask {
        ProjectBoardTask(
            id: id, projectID: 1, title: "Task \(id)", detail: "", status: .planned, priority: .medium, dueAt: nil
        )
    }

    private func missed(_ id: Int64, reasons: [MissedTaskReviewReason] = [.overdue]) -> MissedTaskReviewItem {
        MissedTaskReviewItem(
            task: task(id), projectTitle: "Launch", reasons: reasons, lastReviewedAt: nil, isNewlyMissed: false
        )
    }

    private func approval(_ id: String) -> AssistantQueueReadModelRow {
        AssistantQueueReadModelRow(
            id: id, state: .waitingReview, stateLabel: "", riskLabel: "", title: "", redactedSummary: "",
            sourcePreview: nil, reviewReason: "", capabilityLabels: [], blockingReason: nil,
            canApprove: true, canRun: false, canDefer: true, canEdit: true, canRetry: false, canReject: true
        )
    }
}
