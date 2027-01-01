import Foundation

public enum SuisuiHarnessScenarioKind: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case providerPromptRegression
    case taskMutationFlow
    case documentScopedAutomation
    case mcpCompatibility
    case accessibilityFocusPath
}

public enum SuisuiHarnessCapability: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case providerPrompt
    case taskMutation
    case documentAutomation
    case mcpToolCall
    case accessibilityAudit
}

public enum SuisuiHarnessAssertion: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case outputMatchesExpected
    case approvalBoundary
    case auditLogRecorded
    case redactedLogs
    case resultDiffRecorded
    case accessibilityFocusPathCovered
}

public enum SuisuiHarnessTaskLifecycleOperation: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case taskList
    case create
    case editContent
    case statusMove
    case automationReview
    case executeContent
    case approvedExecution
    case deleteConfirmation
    case projectCompletion
    case projectDeleteCascade

    public var requiredFocusNodeIDs: [String] {
        switch self {
        case .taskList:
            [
                "project-task-list"
            ]
        case .create:
            [
                "project-board-sidebar",
                "project-board-detail",
                "project-header-add-task",
                "inline-task-title",
                "inline-task-detail",
                "inline-task-create"
            ]
        case .editContent:
            [
                "task-card-open-details",
                "task-inspector-title",
                "task-inspector-detail",
                "task-inspector-save"
            ]
        case .statusMove:
            [
                "task-status-move-controls",
                "task-status-move-in_progress"
            ]
        case .automationReview:
            [
                "project-board-task-auto-execution-review",
                "task-auto-execution-review"
            ]
        case .executeContent:
            [
                "task-auto-execution-run-plan",
                "approved-execution-receipt"
            ]
        case .approvedExecution:
            [
                "approved-execution-receipt"
            ]
        case .deleteConfirmation:
            [
                "task-inspector-delete",
                "task-inspector-delete-confirmation-cancel",
                "task-inspector-delete-confirmation-confirm"
            ]
        case .projectCompletion:
            [
                "project-inspector-complete"
            ]
        case .projectDeleteCascade:
            [
                "project-inspector-delete",
                "project-inspector-delete-confirmation-cancel",
                "project-inspector-delete-confirmation-confirm"
            ]
        }
    }
}

public enum SuisuiHarnessTodayCockpitOperation: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case openToday
    case captureCommand
    case commonActions
    case focusSuggestions
    case localFocusAndPlanning
    case railContext
    case railActions

    public var requiredFocusNodeIDs: [String] {
        switch self {
        case .openToday:
            [
                "work-destination-today",
                "today-workflow"
            ]
        case .captureCommand:
            [
                "today-primary-action",
                "today-briefing-panel",
                "today-command-capture-field"
            ]
        case .commonActions:
            [
                "today-secondary-actions-menu"
            ]
        case .focusSuggestions:
            [
                "today-focus-recommendation"
            ]
        case .localFocusAndPlanning:
            [
                "today-primary-action",
                "today-flow-strip"
            ]
        case .railContext:
            [
                "today-assistant-rail",
                "today-rail-next-action",
                "today-rail-task-detail"
            ]
        case .railActions:
            [
                "today-rail-actions-menu"
            ]
        }
    }
}

public struct SuisuiHarnessScenario: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: SuisuiHarnessScenarioKind
    public var requiredCapabilities: [SuisuiHarnessCapability]
    public var expectedMutations: [SyncTaskMutationPayload]
    public var assertions: [SuisuiHarnessAssertion]
    public var requiredTaskLifecycleOperations: [SuisuiHarnessTaskLifecycleOperation]
    public var requiredTodayCockpitOperations: [SuisuiHarnessTodayCockpitOperation]
    public var requiredDocumentDeliverableKinds: [DocumentAutomationOutputKind]

    public init(
        id: String,
        name: String,
        kind: SuisuiHarnessScenarioKind,
        requiredCapabilities: [SuisuiHarnessCapability],
        expectedMutations: [SyncTaskMutationPayload],
        assertions: [SuisuiHarnessAssertion],
        requiredTaskLifecycleOperations: [SuisuiHarnessTaskLifecycleOperation] = [],
        requiredTodayCockpitOperations: [SuisuiHarnessTodayCockpitOperation] = [],
        requiredDocumentDeliverableKinds: [DocumentAutomationOutputKind] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.requiredCapabilities = requiredCapabilities
        self.expectedMutations = expectedMutations
        self.assertions = assertions
        self.requiredTaskLifecycleOperations = requiredTaskLifecycleOperations
        self.requiredTodayCockpitOperations = requiredTodayCockpitOperations
        self.requiredDocumentDeliverableKinds = requiredDocumentDeliverableKinds
    }

    public static let completeTaskLifecycleOperations: [SuisuiHarnessTaskLifecycleOperation] = [
        .taskList,
        .create,
        .editContent,
        .statusMove,
        .automationReview,
        // Keep content execution distinct so review-only MCP coverage cannot hide a missing user-visible run path.
        .executeContent,
        .approvedExecution,
        .deleteConfirmation,
        // Project deletion cascades to local tasks, so the pseudo VoiceOver
        // contract keeps the project-level completion/delete path explicit
        // instead of inferring it from task CRUD coverage.
        .projectCompletion,
        .projectDeleteCascade
    ]

    public static let completeDocumentDeliverableKinds: [DocumentAutomationOutputKind] = [
        .preparationChecklist,
        .draftArtifact,
        .releaseNotes,
        .pullRequestPlan
    ]

    public static let completeTodayCockpitOperations: [SuisuiHarnessTodayCockpitOperation] = [
        .openToday,
        .captureCommand,
        .commonActions,
        .focusSuggestions,
        .localFocusAndPlanning,
        .railContext,
        .railActions
    ]

    public static func requiredFocusNodeIDs(
        for operations: [SuisuiHarnessTaskLifecycleOperation]
    ) -> [String] {
        let operationNodeIDs = Set(operations.flatMap(\.requiredFocusNodeIDs))
        // Operation order is not always VoiceOver traversal order. Keep the
        // canonical AX path as the final ordering source so the harness can
        // prove create/edit/review/run/delete without reordering focus steps.
        return AccessibilityFocusPathRequirement.taskLifecycleAndExecution.requiredNodeIDs
            .filter { operationNodeIDs.contains($0) }
    }

    public static func requiredTodayCockpitFocusNodeIDs(
        for operations: [SuisuiHarnessTodayCockpitOperation]
    ) -> [String] {
        let operationNodeIDs = Set(operations.flatMap(\.requiredFocusNodeIDs))
        // Today renders differently across horizontal and vertical layouts.
        // Filter through the canonical requirement so operation coverage does
        // not accidentally encode a layout-specific traversal order.
        return AccessibilityFocusPathRequirement.todayCockpit.requiredNodeIDs
            .filter { operationNodeIDs.contains($0) }
    }

    public func missingTaskLifecycleOperations(
        required: [SuisuiHarnessTaskLifecycleOperation] = SuisuiHarnessScenario.completeTaskLifecycleOperations
    ) -> [SuisuiHarnessTaskLifecycleOperation] {
        let covered = Set(requiredTaskLifecycleOperations)
        return required.filter { !covered.contains($0) }
    }

    public func missingTodayCockpitOperations(
        required: [SuisuiHarnessTodayCockpitOperation] = SuisuiHarnessScenario.completeTodayCockpitOperations
    ) -> [SuisuiHarnessTodayCockpitOperation] {
        let covered = Set(requiredTodayCockpitOperations)
        return required.filter { !covered.contains($0) }
    }

    public func missingDocumentDeliverableKinds(
        required: [DocumentAutomationOutputKind] = SuisuiHarnessScenario.completeDocumentDeliverableKinds
    ) -> [DocumentAutomationOutputKind] {
        required.filter { !requiredDocumentDeliverableKinds.contains($0) }
    }

    public static func templateCatalog() -> [SuisuiHarnessScenario] {
        [
            SuisuiHarnessScenario(
                id: "provider-prompt-regression",
                name: "Provider prompt regression",
                kind: .providerPromptRegression,
                requiredCapabilities: [.providerPrompt],
                expectedMutations: [
                    SyncTaskMutationPayload(
                        operation: .create,
                        title: "Draft launch checklist",
                        source: .conversation,
                        approvalState: .pendingApproval
                    )
                ],
                assertions: [.outputMatchesExpected, .approvalBoundary, .auditLogRecorded]
            ),
            SuisuiHarnessScenario(
                id: "task-mutation-flow",
                name: "Task mutation flow",
                kind: .taskMutationFlow,
                requiredCapabilities: [.taskMutation],
                expectedMutations: [
                    SyncTaskMutationPayload(
                        operation: .create,
                        title: "Capture inbox task",
                        source: .conversation,
                        approvalState: .pendingApproval
                    ),
                    SyncTaskMutationPayload(
                        taskID: 1,
                        operation: .update,
                        status: "in_progress",
                        source: .conversation,
                        approvalState: .pendingApproval
                    ),
                    SyncTaskMutationPayload(
                        taskID: 1,
                        operation: .complete,
                        status: "completed",
                        source: .conversation,
                        approvalState: .pendingApproval
                    ),
                    SyncTaskMutationPayload(
                        taskID: 1,
                        operation: .updateDueDate,
                        dueAt: "2026-06-22T09:00:00Z",
                        source: .conversation,
                        approvalState: .pendingApproval
                    ),
                    SyncTaskMutationPayload(
                        taskID: 1,
                        operation: .moveProject,
                        projectID: 10,
                        source: .conversation,
                        approvalState: .pendingApproval
                    )
                ],
                assertions: [.approvalBoundary, .auditLogRecorded, .resultDiffRecorded],
                // Delete confirmation and approved execution are lifecycle
                // requirements, not hosted-MCP mutations: external automation
                // stays review-only while the UI/AX path must still prove them.
                requiredTaskLifecycleOperations: Self.completeTaskLifecycleOperations
            ),
            SuisuiHarnessScenario(
                id: "document-scoped-automation",
                name: "Document-scoped automation",
                kind: .documentScopedAutomation,
                requiredCapabilities: [.documentAutomation],
                expectedMutations: [],
                assertions: [.approvalBoundary, .auditLogRecorded, .redactedLogs],
                // Document automation creates review artifacts, not only task
                // mutations; the harness requires every public-alpha deliverable
                // so a planner change cannot silently drop release/PR output.
                requiredDocumentDeliverableKinds: Self.completeDocumentDeliverableKinds
            ),
            SuisuiHarnessScenario(
                id: "mcp-compatibility",
                name: "MCP compatibility",
                kind: .mcpCompatibility,
                requiredCapabilities: [.mcpToolCall],
                expectedMutations: [],
                assertions: [.approvalBoundary, .auditLogRecorded, .redactedLogs, .resultDiffRecorded]
            ),
            SuisuiHarnessScenario(
                id: "mcp-pseudo-voiceover-focus-path",
                name: "MCP pseudo VoiceOver focus path",
                kind: .accessibilityFocusPath,
                requiredCapabilities: [.mcpToolCall, .accessibilityAudit],
                expectedMutations: [],
                assertions: [.outputMatchesExpected, .approvalBoundary, .auditLogRecorded, .redactedLogs, .resultDiffRecorded, .accessibilityFocusPathCovered],
                requiredTaskLifecycleOperations: Self.completeTaskLifecycleOperations,
                requiredTodayCockpitOperations: Self.completeTodayCockpitOperations
            )
        ]
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case requiredCapabilities
        case expectedMutations
        case assertions
        case requiredTaskLifecycleOperations
        case requiredTodayCockpitOperations
        case requiredDocumentDeliverableKinds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(SuisuiHarnessScenarioKind.self, forKey: .kind)
        requiredCapabilities = try container.decode([SuisuiHarnessCapability].self, forKey: .requiredCapabilities)
        expectedMutations = try container.decode([SyncTaskMutationPayload].self, forKey: .expectedMutations)
        assertions = try container.decode([SuisuiHarnessAssertion].self, forKey: .assertions)
        requiredTaskLifecycleOperations = try container.decodeIfPresent(
            [SuisuiHarnessTaskLifecycleOperation].self,
            forKey: .requiredTaskLifecycleOperations
        ) ?? []
        requiredTodayCockpitOperations = try container.decodeIfPresent(
            [SuisuiHarnessTodayCockpitOperation].self,
            forKey: .requiredTodayCockpitOperations
        ) ?? []
        requiredDocumentDeliverableKinds = try container.decodeIfPresent(
            [DocumentAutomationOutputKind].self,
            forKey: .requiredDocumentDeliverableKinds
        ) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(requiredCapabilities, forKey: .requiredCapabilities)
        try container.encode(expectedMutations, forKey: .expectedMutations)
        try container.encode(assertions, forKey: .assertions)
        try container.encode(requiredTaskLifecycleOperations, forKey: .requiredTaskLifecycleOperations)
        try container.encode(requiredTodayCockpitOperations, forKey: .requiredTodayCockpitOperations)
        try container.encode(requiredDocumentDeliverableKinds, forKey: .requiredDocumentDeliverableKinds)
    }
}

public enum SuisuiHarnessRunTrigger: String, Codable, Equatable, Sendable {
    case local
    case cloudTriggered
}

public enum SuisuiHarnessRunStatus: String, Codable, Equatable, Sendable {
    case passed
    case failed
}

public struct SuisuiHarnessStepResult: Codable, Equatable, Sendable {
    public var id: String
    public var status: SuisuiHarnessRunStatus
    public var expected: String
    public var actual: String
    public var failureReason: String?
    public var durationMilliseconds: Int

    public init(
        id: String,
        status: SuisuiHarnessRunStatus,
        expected: String,
        actual: String,
        failureReason: String?,
        durationMilliseconds: Int
    ) {
        self.id = id
        self.status = status
        self.expected = expected
        self.actual = actual
        self.failureReason = failureReason
        self.durationMilliseconds = durationMilliseconds
    }
}

public enum SuisuiHarnessLogLevel: String, Codable, Equatable, Sendable {
    case info
    case warning
    case error
}

public struct SuisuiHarnessLogEntry: Codable, Equatable, Sendable {
    public var level: SuisuiHarnessLogLevel
    public var message: String

    public init(level: SuisuiHarnessLogLevel, message: String) {
        self.level = level
        self.message = message
    }
}

public struct SuisuiHarnessDiff: Codable, Equatable, Sendable {
    public var stepID: String
    public var expected: String
    public var actual: String

    public init(stepID: String, expected: String, actual: String) {
        self.stepID = stepID
        self.expected = expected
        self.actual = actual
    }
}

public struct SuisuiHarnessResultShape: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var fields: [String]

    public init(schemaVersion: Int, fields: [String]) {
        self.schemaVersion = schemaVersion
        self.fields = fields
    }
}

public struct SuisuiHarnessResultEnvelope: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var trigger: SuisuiHarnessRunTrigger
    public var scenarioKind: SuisuiHarnessScenarioKind
    public var status: SuisuiHarnessRunStatus
    public var stepCount: Int
    public var hasDiff: Bool
    public var hasRedactedLogs: Bool

    public init(
        schemaVersion: Int = 1,
        trigger: SuisuiHarnessRunTrigger,
        scenarioKind: SuisuiHarnessScenarioKind,
        status: SuisuiHarnessRunStatus,
        stepCount: Int,
        hasDiff: Bool,
        hasRedactedLogs: Bool
    ) {
        self.schemaVersion = schemaVersion
        self.trigger = trigger
        self.scenarioKind = scenarioKind
        self.status = status
        self.stepCount = stepCount
        self.hasDiff = hasDiff
        self.hasRedactedLogs = hasRedactedLogs
    }

    public var shape: SuisuiHarnessResultShape {
        SuisuiHarnessResultShape(
            schemaVersion: schemaVersion,
            fields: [
                "schemaVersion",
                "trigger",
                "scenarioKind",
                "status",
                "stepCount",
                "hasDiff",
                "hasRedactedLogs"
            ]
        )
    }
}

public struct SuisuiHarnessRun: Codable, Equatable, Sendable {
    public var id: String
    public var scenario: SuisuiHarnessScenario
    public var trigger: SuisuiHarnessRunTrigger
    public var status: SuisuiHarnessRunStatus
    public var startedAt: String
    public var finishedAt: String
    public var steps: [SuisuiHarnessStepResult]
    public var diff: SuisuiHarnessDiff?
    public var failureReason: String?
    public var redactedLogs: [SuisuiHarnessLogEntry]
    public var resultEnvelope: SuisuiHarnessResultEnvelope

    public init(
        id: String,
        scenario: SuisuiHarnessScenario,
        trigger: SuisuiHarnessRunTrigger,
        status: SuisuiHarnessRunStatus,
        startedAt: String,
        finishedAt: String,
        steps: [SuisuiHarnessStepResult],
        diff: SuisuiHarnessDiff?,
        failureReason: String?,
        redactedLogs: [SuisuiHarnessLogEntry],
        resultEnvelope: SuisuiHarnessResultEnvelope
    ) {
        self.id = id
        self.scenario = scenario
        self.trigger = trigger
        self.status = status
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.steps = steps
        self.diff = diff
        self.failureReason = failureReason
        self.redactedLogs = redactedLogs
        self.resultEnvelope = resultEnvelope
    }

    public static func completed(
        id: String,
        scenario: SuisuiHarnessScenario,
        trigger: SuisuiHarnessRunTrigger,
        startedAt: String,
        finishedAt: String,
        steps: [SuisuiHarnessStepResult],
        logs: [SuisuiHarnessLogEntry]
    ) -> SuisuiHarnessRun {
        let status: SuisuiHarnessRunStatus = steps.contains { $0.status == .failed } ? .failed : .passed
        let diff = steps.first { $0.status == .failed || $0.expected != $0.actual }.map {
            SuisuiHarnessDiff(stepID: $0.id, expected: $0.expected, actual: $0.actual)
        }
        let failureReason = steps.first(where: { $0.status == .failed })?.failureReason
        let resultEnvelope = SuisuiHarnessResultEnvelope(
            trigger: trigger,
            scenarioKind: scenario.kind,
            status: status,
            stepCount: steps.count,
            hasDiff: diff != nil,
            hasRedactedLogs: !logs.isEmpty
        )

        return SuisuiHarnessRun(
            id: id,
            scenario: scenario,
            trigger: trigger,
            status: status,
            startedAt: startedAt,
            finishedAt: finishedAt,
            steps: steps,
            diff: diff,
            failureReason: failureReason,
            redactedLogs: logs,
            resultEnvelope: resultEnvelope
        )
    }

    public func redacted() -> SuisuiHarnessRun {
        let redactor = DeveloperSecretRedactor()
        let redactedSteps = steps.map {
            SuisuiHarnessStepResult(
                id: $0.id,
                status: $0.status,
                expected: redactor.redact($0.expected).text,
                actual: redactor.redact($0.actual).text,
                failureReason: $0.failureReason.map { redactor.redact($0).text },
                durationMilliseconds: $0.durationMilliseconds
            )
        }
        let redactedDiff = diff.map {
            SuisuiHarnessDiff(
                stepID: $0.stepID,
                expected: redactor.redact($0.expected).text,
                actual: redactor.redact($0.actual).text
            )
        }
        let redactedLogs = redactedLogs.map {
            SuisuiHarnessLogEntry(level: $0.level, message: redactor.redact($0.message).text)
        }

        return SuisuiHarnessRun(
            id: id,
            scenario: scenario,
            trigger: trigger,
            status: status,
            startedAt: startedAt,
            finishedAt: finishedAt,
            steps: redactedSteps,
            diff: redactedDiff,
            failureReason: failureReason.map { redactor.redact($0).text },
            redactedLogs: redactedLogs,
            resultEnvelope: resultEnvelope
        )
    }

    public var syncPayload: SyncHarnessRunPayload {
        SyncHarnessRunPayload(
            id: id,
            scenario: scenario.id,
            status: status.rawValue,
            scenarioKind: scenario.kind.rawValue,
            trigger: trigger.rawValue,
            failureReason: failureReason,
            diffSummary: diff.map { "\($0.stepID): \($0.expected) -> \($0.actual)" },
            redactedLogCount: redactedLogs.count
        )
    }
}

public struct SuisuiHarnessAccessibilityAuditRunner: Sendable {
    public init() {}

    public func run(
        id: String,
        trigger: SuisuiHarnessRunTrigger,
        startedAt: String,
        finishedAt: String,
        nodes: [AccessibilityNodeSnapshot],
        approvedExecutionReceipt: ApprovedAutomationExecutionReceipt? = nil,
        requirements: AccessibilityFocusPathRequirement = .taskLifecycleAndExecution
    ) -> SuisuiHarnessRun {
        let scenario = Self.accessibilityScenario()
        let result = AccessibilityFocusPathAudit().audit(nodes: nodes, requirements: requirements)
        // Runtime AX snapshots can report dynamic IDs or whole-snapshot ID
        // defects. Map them back into harness steps so a complete-looking
        // required path cannot hide an untargetable MCP/VoiceOver node.
        let findingsByNodeID = Dictionary(
            grouping: result.findings.compactMap { finding -> (String, AccessibilityFocusPathFinding)? in
                guard let reportingNodeID = reportingNodeID(for: finding.nodeID, requirements: requirements) else {
                    return nil
                }
                return (reportingNodeID, finding)
            },
            by: \.0
        )
        .mapValues { $0.map(\.1) }
        let snapshotFindingSteps = result.findings
            .filter { reportingNodeID(for: $0.nodeID, requirements: requirements) == nil }
            .map(snapshotStep)

        // Emit one harness step per required focus node so a broad MCP smoke
        // cannot hide one missing create/edit/execute/delete control behind a
        // single aggregate "accessibility passed" line.
        let focusSteps = requirements.requiredNodeIDs.map { nodeID in
            step(for: nodeID, findings: findingsByNodeID[nodeID] ?? [], coveredNodeIDs: result.coveredRequiredNodeIDs)
        }
        let receiptSteps = requirements.requiredNodeIDs.contains("task-auto-execution-run-plan")
            ? [approvedExecutionReceiptStep(approvedExecutionReceipt)]
            : []
        let steps = focusSteps + snapshotFindingSteps + receiptSteps
        let receiptCoveredCount = receiptSteps.filter { $0.status == .passed }.count
        let logs = [
            SuisuiHarnessLogEntry(
                level: result.findings.isEmpty ? .info : .error,
                message: "MCP pseudo VoiceOver focus path covered=\(result.coveredRequiredNodeIDs.count)/\(requirements.requiredNodeIDs.count) findings=\(result.findings.count)"
            )
        ] + (receiptSteps.isEmpty ? [] : [
            SuisuiHarnessLogEntry(
                level: receiptCoveredCount == receiptSteps.count ? .info : .error,
                message: "MCP pseudo VoiceOver approved execution receipt covered=\(receiptCoveredCount)/\(receiptSteps.count)"
            )
        ]) + result.findings.map {
            SuisuiHarnessLogEntry(level: .warning, message: "\($0.kind.rawValue): \($0.message)")
        } + receiptSteps.compactMap { step in
            step.failureReason.map {
                SuisuiHarnessLogEntry(level: .warning, message: $0)
            }
        }

        return SuisuiHarnessRun.completed(
            id: id,
            scenario: scenario,
            trigger: trigger,
            startedAt: startedAt,
            finishedAt: finishedAt,
            steps: steps,
            logs: logs
        )
    }

    private func reportingNodeID(
        for nodeID: String,
        requirements: AccessibilityFocusPathRequirement
    ) -> String? {
        // Audit matching and harness reporting must agree on nested dynamic
        // identifiers, otherwise the diff can blame a neighboring control.
        if let dynamicNodeID = requirements.resolvedDynamicRequiredNodeID(for: nodeID) {
            return dynamicNodeID
        }

        if requirements.requiredNodeIDs.contains(nodeID) {
            return nodeID
        }

        return nil
    }

    private func snapshotStep(
        for finding: AccessibilityFocusPathFinding
    ) -> SuisuiHarnessStepResult {
        let expected = "focus path snapshot has targetable and unique accessibility identifiers"
        let actual = "\(finding.kind.rawValue): \(finding.message)"

        return SuisuiHarnessStepResult(
            id: "focus-path-snapshot-\(finding.kind.rawValue)",
            status: .failed,
            expected: expected,
            actual: actual,
            failureReason: actual,
            durationMilliseconds: 0
        )
    }

    private static func accessibilityScenario() -> SuisuiHarnessScenario {
        SuisuiHarnessScenario.templateCatalog()
            .first(where: { $0.kind == .accessibilityFocusPath })
            ?? SuisuiHarnessScenario(
                id: "mcp-pseudo-voiceover-focus-path",
                name: "MCP pseudo VoiceOver focus path",
                kind: .accessibilityFocusPath,
                requiredCapabilities: [.mcpToolCall, .accessibilityAudit],
                expectedMutations: [],
                assertions: [.accessibilityFocusPathCovered],
                requiredTaskLifecycleOperations: SuisuiHarnessScenario.completeTaskLifecycleOperations,
                requiredTodayCockpitOperations: SuisuiHarnessScenario.completeTodayCockpitOperations
            )
    }

    private func step(
        for nodeID: String,
        findings: [AccessibilityFocusPathFinding],
        coveredNodeIDs: [String]
    ) -> SuisuiHarnessStepResult {
        let expected = "required focus path node present and descriptive"
        let actual: String
        let status: SuisuiHarnessRunStatus
        let failureReason: String?

        if findings.isEmpty, coveredNodeIDs.contains(nodeID) {
            actual = expected
            status = .passed
            failureReason = nil
        } else {
            actual = findings.isEmpty
                ? "missingRequiredNode: Missing required accessibility node \(nodeID)."
                : findings.map { "\($0.kind.rawValue): \($0.message)" }.joined(separator: " | ")
            status = .failed
            failureReason = actual
        }

        return SuisuiHarnessStepResult(
            id: "focus-path-\(nodeID)",
            status: status,
            expected: expected,
            actual: actual,
            failureReason: failureReason,
            durationMilliseconds: 0
        )
    }

    private func approvedExecutionReceiptStep(
        _ receipt: ApprovedAutomationExecutionReceipt?
    ) -> SuisuiHarnessStepResult {
        let expected = "redacted approved automation execution receipt present"
        let status: SuisuiHarnessRunStatus
        let actual: String
        let failureReason: String?

        if let receipt {
            let problems = approvedExecutionReceiptProblems(receipt)
            if problems.isEmpty {
                status = .passed
                actual = expected
                failureReason = nil
            } else {
                status = .failed
                actual = problems.joined(separator: " | ")
                failureReason = actual
            }
        } else {
            status = .failed
            actual = "missingApprovedExecutionReceipt: Run approved plan must emit a redacted execution receipt."
            failureReason = actual
        }

        return SuisuiHarnessStepResult(
            id: "approved-execution-receipt",
            status: status,
            expected: expected,
            actual: actual,
            failureReason: failureReason,
            durationMilliseconds: 0
        )
    }

    private func approvedExecutionReceiptProblems(
        _ receipt: ApprovedAutomationExecutionReceipt
    ) -> [String] {
        var problems: [String] = []
        if receipt.taskID <= 0 {
            problems.append("missingTaskID: approved execution receipt must include the local task id.")
        }
        if receipt.projectID <= 0 {
            problems.append("missingProjectID: approved execution receipt must include the local project id.")
        }
        if receipt.statusBefore == receipt.statusAfter {
            problems.append("statusDidNotChange: approved execution receipt must record a before/after task status transition.")
        }
        if receipt.statusAfter != .inProgress {
            problems.append("unexpectedStatusAfter: first approved local execution should move the task into active work.")
        }
        if receipt.redactedTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("missingTaskTitle: approved execution receipt must include the reviewed task title.")
        }
        // A title-only receipt cannot prove the reviewed task content was executed.
        if receipt.redactedTaskDetail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("missingTaskDetail: approved execution receipt must include the reviewed task detail.")
        }
        if receipt.reviewReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("missingReviewReason: approved execution receipt must include the review reason.")
        }

        let redactor = DeveloperSecretRedactor()
        let remainingSecretCount = [
            receipt.redactedTaskTitle,
            receipt.redactedTaskDetail,
            receipt.reviewReason
        ].reduce(0) { count, value in
            count + redactor.redact(value).report.replacementCount
        }
        if remainingSecretCount > 0 {
            problems.append("unredactedSecret: approved execution receipt still contains secret-like content.")
        }

        return problems
    }
}
