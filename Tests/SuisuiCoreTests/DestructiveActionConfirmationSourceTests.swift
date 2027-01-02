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
        let confirmation = try slice(header, from: "InlineActionConfirmation(", to: "private var title")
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
        XCTAssertTrue(composer.contains(".disabled(isConfirmingDiscard)"))
        XCTAssertTrue(composer.contains("if cancelBehavior != .unavailable"), "nothing to cancel means no Cancel")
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
                viewModel.write("")
        """), "confirming must clear input exactly like the pre-confirmation Cancel")
        XCTAssertEqual(occurrences(of: "viewModel.write(\"\")", in: composer), 1)
    }

    func testRowRejectConfirmsAndRejectsTheRevisionTheUserSaw() throws {
        let source = try readPackageFile(queuePath)
        let row = try slice(source, from: "struct AssistantQueueRow: View", to: "private var approveButton: some View")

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
        let confirm = try slice(source, from: "private func confirmReject()", to: "private var approveButton")
        XCTAssertTrue(confirm.contains("""
                guard let revision = pendingRejectRevision else { return }
                pendingRejectRevision = nil
                _ = viewModel.rejectAssistantQueueItem(
                    id: row.id,
                    expectedMutationRevision: revision
                )
        """))
    }

    func testRejectSelectedConfirmsExactlyTheRowsShownWhenItOpened() throws {
        let source = try readPackageFile(queuePath)
        let toolbar = try slice(source, from: "private struct AssistantQueueBatchToolbar", to: "struct AssistantQueueRow: View")

        XCTAssertFalse(toolbar.contains("viewModel.rejectSelectedAssistantQueueItems()"), "confirm must not reread the live selection")
        XCTAssertEqual(occurrences(of: "viewModel.rejectAssistantQueueItems(", in: toolbar), 1)
        XCTAssertTrue(toolbar.contains("""
                    Button {
                        pinnedReject = viewModel.pinnedSelectedAssistantQueueItems
                    } label: {
                        Label("Reject selected", systemImage: "xmark.circle")
                    }
        """), "the button pins the rows and revisions shown")
        XCTAssertTrue(toolbar.contains("""
                    if let pinned = pinnedReject, !pinned.isEmpty {
                        InlineActionConfirmation(
                            title: localizedCount(
                                pinned.count,
        """), "the count comes from the pinned set")
        XCTAssertTrue(toolbar.contains("""
                            confirmAction: {
                                pinnedReject = nil
                                _ = viewModel.rejectAssistantQueueItems(pinned: pinned)
                            },
                            cancelAction: { pinnedReject = nil }
        """))
        XCTAssertTrue(toolbar.contains("one: \"Reject %d selected action?\""))
        XCTAssertTrue(toolbar.contains("other: \"Reject %d selected actions?\""))
        XCTAssertTrue(toolbar.contains("accessibilityIdentifier: \"assistant-queue-batch-reject-confirmation\""))
    }

    func testApproveAllReschedulesConfirmsExactlyTheSuggestionsShown() throws {
        let source = try readPackageFile(queuePath)
        let workflow = try slice(source, from: "struct AssistantQueueWorkflowView", to: "private func focusTriageControls()")

        XCTAssertFalse(workflow.contains("viewModel.approveAllRescheduleSuggestions()"), "confirm must not reread the live suggestions")
        XCTAssertEqual(occurrences(of: "viewModel.approveRescheduleSuggestions(", in: workflow), 1)
        XCTAssertTrue(workflow.contains("""
                                pinnedReschedules = viewModel.pinnedOpenRescheduleSuggestions
                            } label: {
                                Label("Approve all reschedules", systemImage: "checkmark.seal.fill")
        """))
        XCTAssertTrue(workflow.contains("""
                    openSuggestionIDs: pinned.ids,
                    rows: snapshot.rows
        """), "the preview lists exactly the pinned suggestions")
        XCTAssertTrue(workflow.contains("details: preview.details"))
        XCTAssertTrue(workflow.contains("""
                    confirmAction: {
                        pinnedReschedules = nil
                        _ = viewModel.approveRescheduleSuggestions(pinned: pinned)
                    },
                    cancelAction: { pinnedReschedules = nil }
        """))
        XCTAssertTrue(workflow.contains("""
                .onChange(of: viewModel.assistantQueueViewFilter) { _, _ in
                    pinnedReschedules = nil
                }
        """), "a filter change hides pinned rows, so it closes the confirmation")
    }

    func testConfirmationControlsAreKeyboardAndVoiceOverReachable() throws {
        let source = try readPackageFile("Sources/SuisuiApp/Views/InlineActionConfirmation.swift")

        XCTAssertTrue(source.contains(".accessibilityElement(children: .contain)"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"\\(accessibilityIdentifier)-cancel\")"))
        XCTAssertTrue(source.contains(".accessibilityIdentifier(\"\\(accessibilityIdentifier)-confirm\")"))
        XCTAssertTrue(source.contains(".focused($keyboardFocus, equals: .cancel)"))
        XCTAssertTrue(source.contains(".accessibilityFocused($accessibilityFocus, equals: .cancel)"))
        XCTAssertFalse(source.contains(".confirmationDialog("), "keep the inline pattern used by inspector deletes")
        // A "%@" format around the action title reads ungrammatically in
        // Japanese (「下書きを破棄を確定」), so Confirm keeps its visible title
        // and Cancel gets a per-dialog hint instead.
        XCTAssertFalse(source.contains("localizedDisplay(\"Confirm %@\""))
        XCTAssertFalse(source.contains("localizedDisplay(\"Cancel %@\""))
        XCTAssertFalse(source.contains(".accessibilityLabel("))
        XCTAssertTrue(source.contains(".accessibilityHint(cancelHint)"))
    }

    func testEveryInlineConfirmationExplainsWhatCancelKeeps() throws {
        let hints = [
            (secretaryPath, "Closes this confirmation without archiving the session."),
            (secretaryPath, "Closes this confirmation and keeps the draft."),
            (queuePath, "Closes this confirmation without rejecting the action."),
            (queuePath, "Closes this confirmation without rejecting the selected actions."),
            (queuePath, "Closes this confirmation without approving any reschedules."),
        ]
        for (path, hint) in hints {
            let source = try readPackageFile(path)
            XCTAssertEqual(occurrences(of: "cancelHint: localizedDisplay(\"\(hint)\")", in: source), 1, hint)
        }
    }

    func testStoredSecretDeleteButtonsOnlyOpenTheConfirmation() throws {
        let ai = try readPackageFile("Sources/SuisuiApp/Views/SettingsAIFeatureView.swift")
        let mcp = try readPackageFile("Sources/SuisuiApp/Views/SettingsMCPFeatureView.swift")
        let dialog = try readPackageFile("Sources/SuisuiApp/Views/StoredSecretDeletion.swift")
        let deletes = [
            ("deleteOpenAIAPIKey", "openAIAPIKey"),
            ("deleteAnthropicAPIKey", "anthropicAPIKey"),
            ("deleteGeminiAPIKey", "geminiAPIKey"),
            ("deleteGroqAPIKey", "groqAPIKey"),
            ("deleteOpenRouterAPIKey", "openRouterAPIKey"),
        ]

        let aiConfirmed = try slice(ai, from: "private func deleteStoredSecret(", to: "private var aiSettingsForm")
        for (deleteCall, secret) in deletes {
            XCTAssertEqual(occurrences(of: "settingsViewModel.\(deleteCall)()", in: ai), 1, deleteCall)
            XCTAssertTrue(aiConfirmed.contains("case .\(secret): settingsViewModel.\(deleteCall)()"), deleteCall)
            XCTAssertEqual(occurrences(of: "deletion: .\(secret)", in: ai), 1, secret)
        }
        // Every provider shares one key form, whose delete button only asks.
        XCTAssertEqual(occurrences(of: "pendingSecretDeletion = ", in: ai), 1)
        XCTAssertTrue(ai.contains("""
                            Button(role: .destructive) {
                                pendingSecretDeletion = deletion
                            } label: {
        """))
        XCTAssertTrue(ai.contains(".storedSecretDeletionConfirmation($pendingSecretDeletion, perform: deleteStoredSecret)"))

        XCTAssertEqual(occurrences(of: "settingsViewModel.deleteKeychainSecret()", in: mcp), 1)
        XCTAssertTrue(mcp.contains("pendingSecretDeletion = .mcpKeychainSecret"))
        let mcpConfirmed = try slice(mcp, from: ".storedSecretDeletionConfirmation($pendingSecretDeletion)", to: "@MainActor")
        XCTAssertTrue(mcpConfirmed.contains("settingsViewModel.deleteKeychainSecret()"))

        XCTAssertTrue(dialog.contains("titleVisibility: .visible"))
        XCTAssertTrue(dialog.contains("Button(localizedDisplay(\"Cancel\"), role: .cancel)"))
        XCTAssertTrue(dialog.contains("Text(verbatim: localizedDisplay(StoredSecretDeletion.messageKey))"))
        XCTAssertTrue(dialog.contains("\"Suisui can't recover this value after it is deleted. To use it again, enter it again.\""))
    }

    func testCustomSmartListDeleteAsksFirstFromEveryTrigger() throws {
        let board = try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardView.swift")
        let projects = try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift")

        // The menu on a smart list is the only trigger, and it routes through onDeleteSmartList.
        XCTAssertEqual(occurrences(of: "onDeleteSmartList(", in: projects), 1)
        XCTAssertEqual(occurrences(of: "onDeleteSmartList: requestSmartListDeletion", in: board), 1)
        XCTAssertFalse(board.contains("onDeleteSmartList: deleteSmartList"))
        let request = try slice(board, from: "private func requestSmartListDeletion(", to: "private func deleteSmartList(")
        XCTAssertTrue(request.contains("pendingSmartListDeletion = smartList"))
        XCTAssertFalse(request.contains("smartListStore"), "requesting must not delete")

        XCTAssertEqual(occurrences(of: "deleteSmartList(smartList)", in: board), 1)
        let dialog = try slice(board, from: "localizedDisplay(\"Delete this smart list?\")", to: ".sheet(")
        XCTAssertTrue(dialog.contains("""
                        Button(localizedDisplay("Delete Smart List"), role: .destructive) {
                            pendingSmartListDeletion = nil
                            deleteSmartList(smartList)
                        }
        """))
        XCTAssertTrue(dialog.contains("""
                        Button(localizedDisplay("Cancel"), role: .cancel) {
                            pendingSmartListDeletion = nil
                        }
        """))
    }

    func testVoiceQuickCapturePanelsAreOnlyReachableFromVisualEvidence() throws {
        // AssistantQueuePanel.onReject / ClarificationPanel.onCancel act
        // immediately, so they must stay off the product route. Only the
        // visual-evidence environment selects the Quick Capture workspace.
        let source = try readPackageFile("Sources/SuisuiApp/Views/VoiceCaptureView.swift")
        let resolver = try slice(source, from: "static func resolved(", to: "private struct VoiceUnderstoodActionCard")
        XCTAssertTrue(resolver.contains("""
                guard environment["SUISUI_VISUAL_EVIDENCE_REFERENCE_INSTANT"] != nil else {
                    return .idle
                }
        """))
        XCTAssertTrue(source.contains("""
                    if surface == .listening || surface == .quickCapture {
        """))
        XCTAssertEqual(occurrences(of: "quickCommandWorkspace\n", in: source), 1)
        XCTAssertEqual(occurrences(of: "AssistantQueuePanel(", in: source), 1)
        XCTAssertEqual(occurrences(of: "ClarificationPanel(", in: source), 1)
        XCTAssertTrue(source.contains("private struct AssistantQueuePanel"))
        XCTAssertTrue(source.contains("private struct ClarificationPanel"))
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
            "and %d more", "Archive this session?",
            "Archived sessions can't be resumed from the Secretary. Tasks, Projects, and pending actions it already created are kept.",
            "Asks for confirmation before archiving this session.", "Discard this draft?",
            "This clears the text you typed. Tasks and Projects are not changed.", "Discard Draft",
            "Approve %d reschedule suggestions?",
            "Each suggestion is approved one by one. Nothing runs until each item passes the execution gate.",
            "Reject %d selected action?", "Reject %d selected actions?",
            "Rejected actions are marked rejected and will not run. Items that can no longer be rejected are left unchanged.",
            "Reject this action?", "It is marked rejected and will not run.",
            "Closes this confirmation without archiving the session.",
            "Closes this confirmation and keeps the draft.",
            "Closes this confirmation without rejecting the action.",
            "Closes this confirmation without rejecting the selected actions.",
            "Closes this confirmation without approving any reschedules.",
            "Delete the saved OpenAI API key?", "Delete the saved Claude API key?",
            "Delete the saved Gemini API key?", "Delete the saved Groq API key?",
            "Delete the saved OpenRouter API key?", "Delete this MCP Keychain secret?",
            "Suisui can't recover this value after it is deleted. To use it again, enter it again.",
            "Delete this smart list?", "This removes the smart list “%@”. Tasks are not changed.",
        ]
        for removed in ["Cancel %@", "Cancels %@ without changing anything.", "Confirm %@", "Confirms %@."] {
            XCTAssertFalse(english.contains("\"\(removed)\" = "), "English: \(removed)")
            XCTAssertFalse(japanese.contains("\"\(removed)\" = "), "Japanese: \(removed)")
        }

        for key in keys {
            // Keys stay stable while the wording shown gets plainer.
            XCTAssertEqual(occurrences(of: "\"\(key)\" = ", in: english), 1, "English: \(key)")
            XCTAssertFalse(english.contains("\"\(key)\" = \"\";"), "English must not be empty: \(key)")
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
