import SuisuiCore
import XCTest
@testable import Suisui

final class DestructiveActionConfirmationTests: XCTestCase {
    func testComposerCancelIsUnavailableWhenIdleWithNothingTyped() {
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .idle, hasClarification: false, draftText: "", clarificationAnswer: ""),
            .unavailable
        )
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .idle, hasClarification: false, draftText: "  \n", clarificationAnswer: ""),
            .unavailable,
            "whitespace is not user work worth confirming"
        )
    }

    func testComposerCancelAsksBeforeDiscardingTypedDraft() {
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .idle, hasClarification: false, draftText: "Email Sato", clarificationAnswer: ""),
            .confirmDiscard
        )
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .reviewReady, hasClarification: false, draftText: "Email Sato", clarificationAnswer: ""),
            .confirmDiscard
        )
    }

    func testComposerCancelAsksBeforeDiscardingTypedClarificationAnswer() {
        XCTAssertEqual(
            VoiceComposerCancelBehavior(
                phase: .needsClarification("Which project?"),
                hasClarification: true,
                draftText: "",
                clarificationAnswer: "Launch"
            ),
            .confirmDiscard
        )
    }

    func testComposerCancelStaysOneStepWhenNoTypedTextWouldBeLost() {
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .recording, hasClarification: false, draftText: "", clarificationAnswer: ""),
            .immediate,
            "stopping a recording with nothing typed keeps its existing one-click cancel"
        )
        XCTAssertEqual(
            VoiceComposerCancelBehavior(
                phase: .needsClarification("Which project?"),
                hasClarification: true,
                draftText: "hidden draft",
                clarificationAnswer: ""
            ),
            .immediate,
            "while clarifying, the visible field is the answer, so an empty answer cancels at once"
        )
        XCTAssertEqual(
            VoiceComposerCancelBehavior(phase: .failed("offline"), hasClarification: false, draftText: "", clarificationAnswer: ""),
            .immediate
        )
    }

    func testRescheduleApprovalPreviewListsExactlyTheSuggestionsInApprovalOrder() {
        let preview = RescheduleApprovalPreview(
            openSuggestionIDs: ["s-2", "s-1"],
            titlesByID: ["s-1": "Write brief", "s-2": "Call vendor", "other": "Not a suggestion"]
        )

        XCTAssertEqual(preview.count, 2)
        XCTAssertEqual(preview.visibleTitles, ["Call vendor", "Write brief"])
        XCTAssertEqual(preview.hiddenCount, 0)
        XCTAssertEqual(preview.details, ["Call vendor", "Write brief"])
    }

    func testRescheduleApprovalPreviewSummarizesSuggestionsBeyondTheVisibleLimit() {
        let ids = (1...7).map { "s-\($0)" }
        let preview = RescheduleApprovalPreview(
            openSuggestionIDs: ids,
            titlesByID: Dictionary(uniqueKeysWithValues: ids.map { ($0, "Task \($0)") })
        )

        XCTAssertEqual(preview.count, 7)
        XCTAssertEqual(preview.visibleTitles.count, RescheduleApprovalPreview.visibleTitleLimit)
        XCTAssertEqual(preview.visibleTitles.first, "Task s-1")
        XCTAssertEqual(preview.hiddenCount, 2)
        XCTAssertEqual(preview.details.count, RescheduleApprovalPreview.visibleTitleLimit + 1)
    }

    func testRescheduleApprovalPreviewFallsBackToIDWhenTitleIsMissing() {
        let preview = RescheduleApprovalPreview(openSuggestionIDs: ["s-9"], titlesByID: [:])

        XCTAssertEqual(preview.visibleTitles, ["s-9"])
    }
}
