import Foundation
import XCTest

/// Source contracts for the inline second step on Secretary and Pending
/// Actions destructive actions. The policies themselves are unit-tested in
/// SuisuiAppTests; these pin that each trigger only opens the confirmation,
/// Cancel only closes it, and Confirm runs the unchanged original effect.
final class DestructiveActionConfirmationSourceTests: XCTestCase {
    private let secretaryPath = "Sources/SuisuiApp/Views/VoiceTaskConversationWorkspaceView.swift"
    private let queuePath = "Sources/SuisuiApp/Views/ProjectWorkflowAssistantQueueView.swift"

    func testArchiveSessionMenuItemOnlyOpensConfirmation() throws {
        let source = try readPackageFile(secretaryPath)
        let header = try slice(source, from: "private struct VoiceTaskConversationWorkspaceHeader", to: "private struct VoiceTaskConversationTurnList")

        XCTAssertTrue(header.contains("""
                            Button("Archive session", role: .destructive) {
                                isConfirmingArchive = true
                            }
        """))
        XCTAssertFalse(header.contains("action: onArchiveSession"), "the menu item must not archive directly")
        XCTAssertEqual(occurrences(of: "onArchiveSession()", in: header), 1)
        let confirmation = try slice(header, from: "InlineActionConfirmation(", to: "private var sessionRow")
        XCTAssertTrue(confirmation.contains("accessibilityIdentifier: \"voice-conversation-archive-confirmation\""))
        XCTAssertTrue(confirmation.contains("""
                            confirmAction: {
                                isConfirmingArchive = false
                                onArchiveSession()
                            },
                            cancelAction: { isConfirmingArchive = false }
        """), "cancel only closes the panel; confirm archives exactly as before")
    }

    func testComposerCancelConfirmsBeforeWipingTypedTextAndKeepsOriginalEffect() throws {
        let source = try readPackageFile(secretaryPath)
        let composer = try slice(source, from: "private struct VoiceTaskConversationComposer", to: "private struct VoiceTaskConversationCloseout")

        XCTAssertTrue(composer.contains("""
                            switch cancelBehavior {
                            case .confirmDiscard:
                                isConfirmingDiscard = true
                            case .immediate:
                                cancelComposerInput()
                            case .unavailable:
                                break
                            }
        """))
        XCTAssertTrue(composer.contains(".disabled(cancelBehavior == .unavailable || isConfirmingDiscard)"))
        XCTAssertTrue(composer.contains("accessibilityIdentifier: \"voice-conversation-discard-confirmation\""))
        XCTAssertTrue(composer.contains("""
                            confirmAction: {
                                isConfirmingDiscard = false
                                cancelComposerInput()
                            },
                            cancelAction: { isConfirmingDiscard = false }
        """))
        let effect = try slice(composer, from: "private func cancelComposerInput()", to: "private func recordingOutputURL()")
        XCTAssertTrue(effect.contains("""
                if viewModel.clarificationQuestion != nil {
                    viewModel.cancelClarification()
                } else {
                    viewModel.cancelCurrentVoiceInput()
                }
                clarificationAnswer = ""
                viewModel.updateDraftText("")
        """), "confirming must clear input exactly like the pre-confirmation Cancel")
        XCTAssertEqual(occurrences(of: "viewModel.updateDraftText(\"\")", in: composer), 1)
    }

    func testRowRejectConfirmsAndRejectsTheRevisionTheUserSaw() throws {
        let source = try readPackageFile(queuePath)
        let row = try slice(source, from: "private struct AssistantQueueRow: View", to: "private var approveButton: some View")

        XCTAssertTrue(row.contains("""
                    Button(role: .destructive) {
                        pendingRejectRevision = row.mutationRevision
                    } label: {
                        Label("Reject", systemImage: "xmark.circle")
                    }
        """), "the menu item must only open the confirmation")
        XCTAssertEqual(occurrences(of: "viewModel.rejectAssistantQueueItem(", in: row), 1)
        XCTAssertTrue(row.contains("accessibilityIdentifier: \"assistant-queue-reject-confirmation-\\(row.id)\""))
        XCTAssertTrue(row.contains("""
                            confirmAction: confirmReject,
                            cancelAction: { pendingRejectRevision = nil }
        """))
        let confirm = try slice(row, from: "private func confirmReject()", to: "private var approveButton")
        XCTAssertTrue(confirm.contains("""
                guard let mutationRevision = pendingRejectRevision else {
                    return
                }
                pendingRejectRevision = nil
                _ = viewModel.rejectAssistantQueueItem(
                    id: row.id,
                    expectedMutationRevision: mutationRevision
                )
        """))
    }

    func testRejectSelectedConfirmsWithSelectedCount() throws {
        let source = try readPackageFile(queuePath)
        let toolbar = try slice(source, from: "private struct AssistantQueueBatchToolbar", to: "private struct AssistantQueueCountStrip")

        XCTAssertEqual(occurrences(of: "viewModel.rejectSelectedAssistantQueueItems()", in: toolbar), 1)
        XCTAssertTrue(toolbar.contains("""
                            confirmAction: {
                                isConfirmingReject = false
                                _ = viewModel.rejectSelectedAssistantQueueItems()
                            },
                            cancelAction: { isConfirmingReject = false }
        """))
        XCTAssertTrue(toolbar.contains("""
                    Button {
                        isConfirmingReject = true
                    } label: {
                        Label("Reject selected", systemImage: "xmark.circle")
                    }
        """))
        XCTAssertTrue(toolbar.contains("one: \"Reject %d selected action?\""))
        XCTAssertTrue(toolbar.contains("other: \"Reject %d selected actions?\""))
        XCTAssertTrue(toolbar.contains("accessibilityIdentifier: \"assistant-queue-batch-reject-confirmation\""))
    }

    func testApproveAllReschedulesPreviewsTheSuggestionsBeforeApproving() throws {
        let source = try readPackageFile(queuePath)
        let workflow = try slice(source, from: "struct AssistantQueueWorkflowView", to: "private func focusTriageControls()")

        XCTAssertEqual(occurrences(of: "viewModel.approveAllRescheduleSuggestions()", in: workflow), 1)
        XCTAssertTrue(workflow.contains("""
                            Button {
                                isConfirmingApproveAllReschedules = true
                            } label: {
                                Label("Approve all reschedules", systemImage: "checkmark.seal.fill")
                            }
        """))
        XCTAssertTrue(workflow.contains("""
                    openSuggestionIDs: viewModel.openRescheduleSuggestionIDs,
                    rows: snapshot.rows
        """), "the preview must come from the same IDs the bulk approval walks")
        XCTAssertTrue(workflow.contains("details: preview.details"))
        XCTAssertTrue(workflow.contains("""
                    confirmAction: {
                        isConfirmingApproveAllReschedules = false
                        _ = viewModel.approveAllRescheduleSuggestions()
                    },
                    cancelAction: { isConfirmingApproveAllReschedules = false }
        """))
    }

    func testConfirmationControlsAreKeyboardAndVoiceOverReachable() throws {
        let source = try readPackageFile("Sources/SuisuiApp/Views/InlineActionConfirmation.swift")

        XCTAssertTrue(source.contains(".accessibilityElement(children: .contain)"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"\\(accessibilityIdentifier)-cancel\")"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"\\(accessibilityIdentifier)-confirm\")"))
        XCTAssertTrue(source.contains(".focused($keyboardFocus, equals: .cancel)"))
        XCTAssertTrue(source.contains(".accessibilityFocused($accessibilityFocus, equals: .cancel)"))
        XCTAssertFalse(source.contains(".confirmationDialog("), "keep the inline pattern used by inspector deletes")
    }

    func testInboxLinkToNewProjectKeepsItsEstablishedUndo() throws {
        let core = try readPackageFile("Sources/SuisuiCore/App/ProjectBoard/ProjectBoard+Inbox.swift")
        let inbox = try readPackageFile("Sources/SuisuiApp/Views/ProjectWorkflowInboxView.swift")
        let convert = try slice(core, from: "public func convertSelectedTaskToProject()", to: "public func scheduleSelectedTaskForToday(")

        XCTAssertTrue(convert.contains("canUndo: true"))
        XCTAssertTrue(inbox.contains("viewModel.undoLastInboxClassification()"))
        XCTAssertTrue(inbox.contains(".accessibilityIdentifier(\"inbox-classification-undo\")"))
    }

    func testNewConfirmationStringsExistInEnglishAndJapanese() throws {
        let english = try readPackageFile("Sources/SuisuiApp/Resources/en.lproj/Localizable.strings")
        let japanese = try readPackageFile("Sources/SuisuiApp/Resources/ja.lproj/Localizable.strings")
        let keys = [
            "Cancel %@", "Cancels %@ without changing anything.", "Confirm %@", "Confirms %@.",
            "and %d more", "Archive this session?",
            "Archived sessions can't be resumed from the Secretary. Tasks, Projects, and pending actions it already created are kept.",
            "Asks for confirmation before archiving this session.", "Discard this draft?",
            "This clears the text you typed. Tasks and Projects are not changed.", "Discard Draft",
            "Approve %d reschedule suggestions?",
            "Each suggestion is approved one by one. Nothing runs until each item passes the execution gate.",
            "Reject %d selected action?", "Reject %d selected actions?",
            "Rejected actions are marked rejected and will not run. Items that can no longer be rejected are left unchanged.",
            "Reject this action?", "It is marked rejected and will not run.",
        ]

        for key in keys {
            XCTAssertEqual(occurrences(of: "\"\(key)\" = \"\(key)\";", in: english), 1, "English: \(key)")
            XCTAssertEqual(occurrences(of: "\"\(key)\" = ", in: japanese), 1, "Japanese: \(key)")
            XCTAssertFalse(japanese.contains("\"\(key)\" = \"\(key)\";"), "Japanese must be translated: \(key)")
        }
    }

    private func slice(_ source: String, from start: String, to end: String) throws -> String {
        let startRange = try XCTUnwrap(source.range(of: start), "missing \(start)")
        let endRange = try XCTUnwrap(
            source.range(of: end, range: startRange.upperBound..<source.endIndex),
            "missing \(end) after \(start)"
        )
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    private func readPackageFile(_ relativePath: String) throws -> String {
        try String(contentsOf: packageRoot().appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func packageRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
                return url
            }
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}
