import XCTest
@testable import SuisuiCore

final class VoiceTaskConversationCommandPreparerTests: XCTestCase {
    func testCreationGrammarMatchesTriageAndPreservesTitle() throws {
        for (input, title) in [("new task", ""), ("create the task", ""), ("リリースメモのタスクを作成して", "リリースメモ"), ("歯医者に行くタスクを作って", "歯医者に行く"), ("Add a task to call the dentist", "call the dentist")] {
            let prepared = try XCTUnwrap(VoiceTaskConversationPreparedBegin.taskCreation(
                transcript: input, triage: triage(input), selectedProjectID: nil,
                at: now, timeZoneIdentifier: "Asia/Tokyo"
            ))
            XCTAssertEqual(prepared.requiredSlots, title.isEmpty ? [.taskTitle] : [])
            XCTAssertEqual(prepared.intents.first?.arguments["title"], title.isEmpty ? nil : .string(title))
        }
    }

    func testPreparingListDoesNotPublishReferences() throws {
        let fixture = try makeFixture()
        _ = try fixture.preparer.prepare(transcript: "List tasks", triage: triage("List tasks"), explicitTaskID: nil, sessionID: fixture.sessionID,
            sourceTurnID: UUID(), selectedProjectID: nil, selectedTaskID: nil, at: now)
        XCTAssertTrue(try fixture.store.listReferences(sessionID: fixture.sessionID, limit: 10).isEmpty)
        XCTAssertTrue(try fixture.store.listTurns(sessionID: fixture.sessionID, before: nil, limit: 10).isEmpty)
    }

    func testExplicitTaskIdentifierResolvesWithoutPriorList() throws {
        let fixture = try makeFixture()
        let input = "Update task #22 due 2031-03-08 priority high"
        let prepared = try XCTUnwrap(fixture.preparer.prepare(transcript: input, triage: triage(input), explicitTaskID: LocalTriageRouter.explicitTaskID(in: input), sessionID: fixture.sessionID,
            sourceTurnID: UUID(), selectedProjectID: nil, selectedTaskID: nil, at: now))
        let date = now
        XCTAssertEqual(VoiceTaskReferenceResolver(now: { date }).resolve(try XCTUnwrap(prepared.referenceRequest)),
            .resolved(.task(id: 22, projectID: 7), reason: .explicitIdentifier))
    }

    func testSelectedTaskAcceptsNaturalDueDateWithoutPriority() throws {
        let fixture = try makeFixture()
        let input = "期限を明日に"
        let prepared = try XCTUnwrap(fixture.preparer.prepare(
            transcript: input,
            triage: triage(input, selectedTaskID: 22),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: UUID(),
            selectedProjectID: 7,
            selectedTaskID: 22,
            at: now
        ))

        XCTAssertEqual(prepared.intents.first?.operation, .updateDueDate)
        XCTAssertNotNil(prepared.intents.first?.arguments["dueAt"])
        XCTAssertNil(prepared.intents.first?.arguments["priority"])
        XCTAssertEqual(prepared.requiredSlots, [])
    }

    func testNaturalDueDateUsesRequestTimeZone() throws {
        let fixture = try makeFixture()
        let input = "期限を明日に"
        let requestTimeZoneID = TimeZone.current.secondsFromGMT(for: now) == 0
            ? "Asia/Tokyo"
            : "UTC"
        let requestTimeZone = try XCTUnwrap(TimeZone(identifier: requestTimeZoneID))
        let prepared = try XCTUnwrap(
            fixture.preparer.prepare(
                transcript: input,
                triage: triage(input, selectedTaskID: 22),
                explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: 7,
                selectedTaskID: 22,
                at: now,
                timeZoneIdentifier: requestTimeZoneID
            )
        )

        let expectedDate = try XCTUnwrap(
            QuickAddDueDateParser.parse(
                "task \(input)",
                now: now,
                timeZone: requestTimeZone
            ).dueAt
        )
        XCTAssertEqual(
            prepared.intents.first?.arguments["dueAt"],
            .string(DeadlineDateParser.string(from: expectedDate))
        )
    }

    func testNaturalDueDateRejectsInvalidRequestTimeZone() throws {
        let fixture = try makeFixture()
        let input = "期限を明日に"

        XCTAssertThrowsError(
            try fixture.preparer.prepare(
                transcript: input,
                triage: triage(input, selectedTaskID: 22),
                explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: 7,
                selectedTaskID: 22,
                at: now,
                timeZoneIdentifier: "Invalid/Timezone"
            )
        ) { error in
            XCTAssertEqual(
                error as? VoiceTaskConversationCommandPreparerError,
                .invalidTimeZoneIdentifier
            )
        }
    }

    func testSelectedTaskKeepsListOrdinalCandidatesForFollowup() throws {
        let fixture = try makeFixture()
        _ = try prepareAndPublish(
            fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: UUID(),
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )

        let input = "Update the second task due date and priority high"
        let prepared = try XCTUnwrap(
            prepareAndPublish(
                fixture,
                transcript: input,
                triage: triage(input, selectedTaskID: 22),
                explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: 7,
                selectedTaskID: 22,
                at: now.addingTimeInterval(60)
            )
        )

        let resolutionDate = now
        XCTAssertEqual(
            VoiceTaskReferenceResolver(now: { resolutionDate }).resolve(
                try XCTUnwrap(prepared.referenceRequest)
            ),
            .resolved(.task(id: 22, projectID: 7), reason: .stableOrdinal)
        )
    }

    func testSelectedTaskAfterListResolvesAnaphoricDueDate() throws {
        let fixture = try makeFixture()
        _ = try prepareAndPublish(
            fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: UUID(),
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )

        let input = "このタスクの期限を明日に"
        let prepared = try XCTUnwrap(
            prepareAndPublish(
                fixture,
                transcript: input,
                triage: triage(input, selectedTaskID: 22),
                explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: 7,
                selectedTaskID: 22,
                at: now.addingTimeInterval(60)
            )
        )

        let referenceRequest = try XCTUnwrap(prepared.referenceRequest)
        XCTAssertNil(referenceRequest.candidateOrderingFingerprint)
        let resolutionDate = now
        XCTAssertEqual(
            VoiceTaskReferenceResolver(now: { resolutionDate }).resolve(referenceRequest),
            .resolved(.task(id: 22, projectID: 7), reason: .selectedTask)
        )
    }

    private func triage(
        _ input: String,
        selectedTaskID: Int64? = nil
    ) -> LocalTriageDecision {
        let normalized = LocalTriageRequest.normalize(input)
        return LocalTriageRouter().evaluate(LocalTriageRequest(
            source: .text,
            normalizedInput: normalized,
            scope: .task,
            availableCapabilities: [.taskRead, .taskWrite],
            supportedOperations: SQLiteVoiceTaskConversationCommandPreparer
                .supportedOperations(
                    for: normalized,
                    hasSelectedTask: selectedTaskID != nil
                ),
            providerReadiness: [],
            dataPolicyVersion: 1,
            frozenAt: now,
            timeZoneID: "UTC",
            selectedTaskID: selectedTaskID
        ))
    }

    private let now = Date(timeIntervalSince1970: 1_930_000_000)

    func testGivenUnapprovedTaskListSpeechWhenRetentionExpiresThenItsBodyIsScrubbed()
        throws
    {
        let fixture = try makeFixture()
        let sourceTurnID = UUID()

        _ = try prepareAndPublish(fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: sourceTurnID,
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )

        let turn = try XCTUnwrap(
            fixture.store.listTurns(
                sessionID: fixture.sessionID,
                before: nil,
                limit: 1
            ).first
        )
        XCTAssertEqual(turn.id, sourceTurnID)
        XCTAssertEqual(turn.rawTranscript, "List tasks")
        XCTAssertNil(turn.userConfirmedText)

        let retentionDate = now.addingTimeInterval(31 * 86_400)
        let snapshot = try fixture.store.retentionSnapshot(
            for: .expiredTranscripts
        )
        let policy = VoiceTaskConversationRetentionPolicy()
        let plan = VoiceTaskConversationRetentionPlanner().plan(
            at: retentionDate,
            policy: policy,
            snapshot: snapshot
        )
        _ = try fixture.store.executeRetention(
            reviewedPlan: plan,
            at: retentionDate,
            policy: policy
        )

        let scrubbed = try XCTUnwrap(
            fixture.store.listTurns(
                sessionID: fixture.sessionID,
                before: nil,
                limit: 1
            ).first
        )
        XCTAssertNil(scrubbed.rawTranscript)
        XCTAssertNil(scrubbed.userConfirmedText)
    }

    func testGivenTaskListThenSecondTaskUpdateWhenClarifiedThenBuildsReview()
        async throws
    {
        let fixture = try makeFixture()
        let listTurnID = UUID()
        let listed = try prepareAndPublish(fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: listTurnID,
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )

        XCTAssertEqual(
            listed?.localAnswerItems.map(\.label),
            ["Prepare review", "Submit summary"]
        )
        XCTAssertEqual(
            try fixture.store.listReferences(
                sessionID: fixture.sessionID,
                limit: 10
            ).map(\.ordinal),
            [0, 1]
        )

        let prepared = try XCTUnwrap(
            prepareAndPublish(fixture,
                transcript:
                    "Update the second task due date and priority high",
                triage: triage("Update the second task due date and priority high"),
            explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: nil,
                selectedTaskID: nil,
                at: now.addingTimeInterval(60)
            )
        )
        let referenceRequest = try XCTUnwrap(
            prepared.referenceRequest
        )
        XCTAssertNotNil(referenceRequest.ordinalReference)
        let resolutionDate = now.addingTimeInterval(60)
        XCTAssertEqual(
            VoiceTaskReferenceResolver(
                now: { resolutionDate }
            ).resolve(referenceRequest),
            .resolved(.task(id: 22, projectID: 7), reason: .stableOrdinal)
        )
        let orchestrator = VoiceTaskConversationOrchestrator(
            stateStore:
                SQLiteVoiceTaskConversationOrchestrationStateStore(
                    connection: fixture.connection
                )
        )
        let route = VoiceCommandRouter().route(
            transcript:
                "Update the second task due date and priority high"
        )
        let first = await orchestrator.handle(
            VoiceTaskConversationInput(
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                event: .begin(
                    route: route,
                    requiredSlots: prepared.requiredSlots,
                    intents: prepared.intents,
                    referenceRequest: prepared.referenceRequest,
                    localAnswerItems: prepared.localAnswerItems
                )
            )
        )
        guard case .clarification(let question) = first else {
            return XCTFail("Expected one due-date clarification")
        }
        XCTAssertEqual(question.slot, .dueDate)

        let outcome = await orchestrator.handle(
            VoiceTaskConversationInput(
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                event: .clarificationAnswer("2031-03-08")
            )
        )
        guard case .review(let plan) = outcome else {
            return XCTFail("Expected approval-gated review")
        }
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertEqual(plan.actions[0].arguments["id"], .number(22))
        XCTAssertEqual(
            plan.actions[0].arguments["dueAt"],
            .string("2031-03-08")
        )
        XCTAssertEqual(
            plan.actions[0].arguments["priority"],
            .string("high")
        )
        XCTAssertTrue(plan.requiresApproval)
    }

    func testGivenTaskSetDriftAfterListWhenUseOrdinalThenFailsClosed()
        async throws
    {
        let fixture = try makeFixture()
        _ = try prepareAndPublish(fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: UUID(),
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )
        _ = try SQLiteTaskStore(connection: fixture.connection).create(
            title: "Newly inserted task",
            projectID: 7
        )
        let prepared = try XCTUnwrap(
            prepareAndPublish(fixture,
                transcript:
                    "Update the second task due 2031-03-08 priority high",
                triage: triage("Update the second task due 2031-03-08 priority high"),
            explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: nil,
                selectedTaskID: nil,
                at: now.addingTimeInterval(60)
            )
        )

        let outcome = await VoiceTaskConversationOrchestrator(
            stateStore:
                SQLiteVoiceTaskConversationOrchestrationStateStore(
                    connection: fixture.connection
                )
        ).handle(
            VoiceTaskConversationInput(
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                event: .begin(
                    route: VoiceCommandRouter().route(
                        transcript:
                            "Update the second task due 2031-03-08 priority high"
                    ),
                    requiredSlots: prepared.requiredSlots,
                    intents: prepared.intents,
                    referenceRequest: prepared.referenceRequest,
                    localAnswerItems: []
                )
            )
        )

        XCTAssertEqual(outcome, .blocked(.referenceUnavailable))
    }

    func testGivenTwoListsAtSameInstantWhenReloadReferencesThenUsesLatestSet()
        throws
    {
        let fixture = try makeFixture()
        let firstTurnID = UUID(
            uuidString: "ffffffff-ffff-ffff-ffff-ffffffffffff"
        )!
        _ = try prepareAndPublish(fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: firstTurnID,
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )
        _ = try SQLiteTaskStore(connection: fixture.connection).create(
            title: "Third task",
            projectID: 7
        )
        let latestTurnID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001"
        )!
        _ = try prepareAndPublish(fixture,
            transcript: "List tasks",
            triage: triage("List tasks"),
            explicitTaskID: nil,
            sessionID: fixture.sessionID,
            sourceTurnID: latestTurnID,
            selectedProjectID: nil,
            selectedTaskID: nil,
            at: now
        )

        let references = try fixture.store.listReferences(
            sessionID: fixture.sessionID,
            limit: 10
        )
        XCTAssertEqual(references.count, 3)
        XCTAssertTrue(
            references.allSatisfy {
                $0.sourceTurnID == latestTurnID
            }
        )
    }

    func testGivenReferenceInsertFailureWhenListThenRollsBackTurnAndReferences()
        throws
    {
        let fixture = try makeFixture()
        try fixture.connection.execute(
            """
            CREATE TRIGGER fail_second_list_reference
            BEFORE INSERT ON voice_task_conversation_references
            WHEN NEW.ordinal = 1
            BEGIN
                SELECT RAISE(ABORT, 'injected reference failure');
            END;
            """
        )

        XCTAssertThrowsError(
            try prepareAndPublish(fixture,
                transcript: "List tasks",
                triage: triage("List tasks"),
            explicitTaskID: nil,
                sessionID: fixture.sessionID,
                sourceTurnID: UUID(),
                selectedProjectID: nil,
                selectedTaskID: nil,
                at: now
            )
        )
        XCTAssertEqual(
            try fixture.connection.queryStrings(
                "SELECT COUNT(*) FROM voice_task_conversation_turns;"
            ),
            ["0"]
        )
        XCTAssertEqual(
            try fixture.connection.queryStrings(
                "SELECT COUNT(*) FROM voice_task_conversation_references;"
            ),
            ["0"]
        )
    }

    private func prepareAndPublish(
        _ fixture: Fixture, transcript: String, triage: LocalTriageDecision, explicitTaskID: Int64?,
        sessionID: UUID, sourceTurnID: UUID, selectedProjectID: Int64?, selectedTaskID: Int64?, at date: Date
    ) throws -> VoiceTaskConversationPreparedBegin? {
        let prepared = try fixture.preparer.prepare(transcript: transcript, triage: triage, explicitTaskID: explicitTaskID,
            sessionID: sessionID, sourceTurnID: sourceTurnID, selectedProjectID: selectedProjectID, selectedTaskID: selectedTaskID, at: date)
        if let prepared { try fixture.preparer.publish(prepared) }
        return prepared
    }

    func testScopedListFollowupExcludesUnprojectedTasks() throws {
        let fixture = try makeFixture()
        _ = try SQLiteTaskStore(connection: fixture.connection).create(title: "Unrelated", projectID: nil)
        _ = try prepareAndPublish(fixture, transcript: "List tasks", triage: triage("List tasks"), explicitTaskID: nil,
            sessionID: fixture.sessionID, sourceTurnID: UUID(), selectedProjectID: 7, selectedTaskID: nil, at: now)
        let input = "Update the second task due 2031-03-08 priority high"
        let prepared = try XCTUnwrap(fixture.preparer.prepare(transcript: input, triage: triage(input), explicitTaskID: nil,
            sessionID: fixture.sessionID, sourceTurnID: UUID(), selectedProjectID: 7, selectedTaskID: nil, at: now))
        let date = now
        XCTAssertEqual(VoiceTaskReferenceResolver(now: { date }).resolve(try XCTUnwrap(prepared.referenceRequest)),
            .resolved(.task(id: 22, projectID: 7), reason: .stableOrdinal))
    }

    private struct Fixture {
        let connection: SQLiteConnection
        let store: SQLiteVoiceTaskConversationStore
        let preparer: SQLiteVoiceTaskConversationCommandPreparer
        let sessionID: UUID
    }

    private func makeFixture() throws -> Fixture {
        let connection = try SQLiteConnection(path: ":memory:")
        try SQLiteMigrationRunner.migrate(
            connection: connection,
            migrations: CoreMigrations.current
        )
        try connection.execute(
            """
            INSERT INTO projects (id, title, status)
            VALUES (7, 'Release', 'active');
            INSERT INTO tasks (id, project_id, title, status)
            VALUES
                (11, 7, 'Prepare review', 'planned'),
                (22, 7, 'Submit summary', 'planned');
            """
        )
        let sessionID = UUID()
        let store = SQLiteVoiceTaskConversationStore(
            connection: connection
        )
        try store.createSession(
            VoiceTaskConversationSession(
                id: sessionID,
                title: "Continuity",
                entryPoint: .voiceCommand,
                createdAt: now
            )
        )
        return Fixture(
            connection: connection,
            store: store,
            preparer: SQLiteVoiceTaskConversationCommandPreparer(
                taskStore: SQLiteTaskStore(connection: connection),
                projectStore: SQLiteProjectStore(connection: connection),
                conversationStore: store
            ),
            sessionID: sessionID
        )
    }

    /// Whatever is numbered on screen has to be what "the second one" means, so
    /// the overdue list is counted by itself and not as part of all tasks.
    func testSecondOneAfterAnOverdueListMeansTheSecondOverdueTask() throws {
        let fixture = try makeFixture()
        try fixture.connection.execute(
            """
            INSERT INTO tasks (id, project_id, title, status, due_at)
            VALUES
                (31, 7, 'Later', 'planned', '2040-01-01T00:00:00Z'),
                (32, 7, 'Late', 'planned', '2031-02-02T00:00:00Z'),
                (33, 7, 'Latest', 'planned', '2031-01-01T00:00:00Z');
            """
        )

        let listed = try XCTUnwrap(prepareAndPublish(
            fixture, transcript: "Show me what is overdue", triage: triage("Show me what is overdue"),
            explicitTaskID: nil, sessionID: fixture.sessionID, sourceTurnID: UUID(),
            selectedProjectID: nil, selectedTaskID: nil, at: now
        ))
        XCTAssertEqual(listed.localAnswerItems.map(\.taskID), [33, 32])

        let all = try XCTUnwrap(fixture.preparer.prepare(
            transcript: "List tasks", triage: triage("List tasks"),
            explicitTaskID: nil, sessionID: fixture.sessionID, sourceTurnID: UUID(),
            selectedProjectID: nil, selectedTaskID: nil, at: now
        ))
        XCTAssertEqual(all.localAnswerItems.map(\.taskID), [33, 32, 31, 11, 22])
    }

    func testACreatedTaskCarriesTheDateThatWasSaid() throws {
        let transcript = "Add a task to see the dentist tomorrow at 3 PM"
        let prepared = try XCTUnwrap(VoiceTaskConversationPreparedBegin.taskCreation(
            transcript: transcript, triage: triage(transcript), selectedProjectID: 7, at: now, timeZoneIdentifier: "UTC"
        ))
        let arguments = try XCTUnwrap(prepared.intents.first?.arguments)

        XCTAssertEqual(arguments["title"], .string("see the dentist"))
        // 2031-02-27 is the day `now` falls on in UTC.
        XCTAssertEqual(arguments["dueAt"], .string("2031-02-28T15:00:00Z"))
        XCTAssertEqual(arguments["projectId"], .number(7))
    }
}
