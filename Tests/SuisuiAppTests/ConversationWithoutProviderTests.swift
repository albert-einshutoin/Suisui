import Foundation
import XCTest
@testable import Suisui
@testable import SuisuiCore

/// The three examples offered in an empty conversation are a promise that they
/// work before any AI account is connected. They are read from the catalogs
/// here, so rewording one in either language has to keep that promise.
@MainActor
final class ConversationWithoutProviderTests: XCTestCase {
    func testOfferedExamplesWorkWithoutAnAIAccountInBothLanguages() async throws {
        for language in [AppLanguagePreference.japanese, .english] {
            let bundle = try XCTUnwrap(localizedDisplayBundle(for: language))
            func example(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }

            let dayPlan = try await reply(to: example("Plan my day"))
            XCTAssertEqual(dayPlan, .dayPlan, "\(language)")

            let overdue = try await reply(to: example("Show me what is overdue"))
            guard case .answer(_, let items, .thisMac) = overdue else {
                XCTFail("\(language): \(String(describing: overdue))")
                continue
            }
            XCTAssertEqual(items.count, 1, "\(language)")

            let added = try await reply(to: example("Add a task to see the dentist on Friday at 3 PM"))
            guard case .proposal(_, _, let steps) = added, let step = steps.first else {
                XCTFail("\(language): \(String(describing: added))")
                continue
            }
            XCTAssertEqual(steps.count, 1, "\(language)")
            XCTAssertEqual(step.tool, .taskCreate, "\(language)")
            XCTAssertEqual(step.title, language == .japanese ? "歯医者に行く" : "see the dentist")
            // 2026-07-07 is a Tuesday, so "Friday" is the 10th.
            let due = try XCTUnwrap(step.date.flatMap { ISO8601DateFormatter().date(from: $0.rawValue) })
            let parts = Calendar(identifier: .gregorian).dateComponents([.month, .day, .hour], from: due)
            XCTAssertEqual([parts.month, parts.day, parts.hour], [7, 10, 15], "\(language)")
        }
    }

    /// Queue items store these sentences in English. One that is missing from a
    /// catalog would reach Japanese readers untranslated on the approval card.
    func testRescheduleSuggestionsAreTranslatedAsWholeSentences() throws {
        let japanese = try XCTUnwrap(localizedDisplayBundle(for: .japanese))
        for reason in [MissedTaskReviewReason.overdue, .stale] {
            for skipsWeekend in [false, true] {
                let item = MissedTaskRescheduleSuggestionPlanner.makeSuggestionItem(
                    taskID: 1, taskTitle: "Ship", reasons: [reason], day: "2026-07-07",
                    rescheduledDueAt: "2026-07-08T18:00:00Z", skipsWeekend: skipsWeekend
                )
                for sentence in [item.redactedSummary, item.reviewReason] {
                    XCTAssertNotEqual(
                        japanese.localizedString(forKey: sentence, value: "missing", table: nil), "missing", sentence
                    )
                }
            }
        }
    }

    // MARK: - Fixtures

    private func reply(to text: String) async throws -> SecretaryReply? {
        let connection = try SQLiteConnection(path: ":memory:")
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: CoreMigrations.current)
        let tasks = SQLiteTaskStore(connection: connection)
        let conversations = SQLiteVoiceTaskConversationStore(connection: connection)
        // Noon keeps the calendar day the same in whatever zone this runs.
        let now = try XCTUnwrap(Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 7, day: 7, hour: 12)
        ))
        _ = try tasks.create(title: "Late", dueAt: "2026-07-01T09:00:00Z")
        _ = try tasks.create(title: "No date")
        let viewModel = VoiceCaptureViewModel(
            audioRecorder: UnusedRecorder(),
            sttProvider: UnusedSTTProvider(),
            llmProvider: UnusedLLMProvider(),
            assistantQueueStore: SQLiteAssistantQueueStore(connection: connection),
            conversationOrchestrator: VoiceTaskConversationOrchestrator(
                stateStore: SQLiteVoiceTaskConversationOrchestrationStateStore(connection: connection, now: { now }),
                conversationStore: conversations,
                taskSnapshotFingerprintProvider: { ConversationTaskSnapshotFingerprint.make(try tasks.get(id: $0)) },
                maximumClarificationTurns: 1
            ),
            conversationCommandPreparer: SQLiteVoiceTaskConversationCommandPreparer(
                taskStore: tasks, projectStore: SQLiteProjectStore(connection: connection),
                conversationStore: conversations
            ),
            conversationSessionID: UUID(),
            now: { now }
        )
        viewModel.configureConversationWorkspace(store: conversations, scope: .init())
        viewModel.write(text)
        await viewModel.sendUnsentText()
        return viewModel.exchanges.last?.reply
    }
}

private final class UnusedRecorder: AudioRecorder {
    var state: AudioRecordingState = .idle
    func start(at _: Date) async throws { throw AudioRecorderError.notRecording }
    func stop(outputURL _: URL, at _: Date) throws -> RecordedAudio { throw AudioRecorderError.notRecording }
    func reset() {}
}

private struct UnusedSTTProvider: SpeechToTextProvider {
    let id = STTProviderID.appleSpeechAnalyzer
    let availability = STTProviderAvailability(providerID: .appleSpeechAnalyzer, isAvailable: true)
    func transcribe(_: RecordedAudio) async throws -> STTTranscript { STTTranscript(text: "") }
}

private struct UnusedLLMProvider: LLMProvider {
    let providerID = "not-connected"
    func generatePlan(for _: PlanningRequest) async throws -> PlanningResponse {
        XCTFail("Nothing may be sent without an AI account")
        throw CancellationError()
    }
}
