import Foundation

public struct SuisuiHarnessDocumentAutomationRunner: Sendable {
    public init() {}

    public func run(
        id: String,
        trigger: SuisuiHarnessRunTrigger,
        startedAt: String,
        finishedAt: String,
        drafts: [DocumentAutomationDeliverableDraft],
        requiredKinds: [DocumentAutomationOutputKind] = SuisuiHarnessScenario.completeDocumentDeliverableKinds
    ) -> SuisuiHarnessRun {
        let scenario = Self.documentAutomationScenario()
        // Emit one step per deliverable kind so a broad "docs automation passed"
        // smoke cannot hide a missing release note, PR plan, or draft artifact.
        let kindSteps = requiredKinds.map { kind in
            step(for: kind, drafts: drafts.filter { $0.kind == kind })
        }
        let steps = kindSteps + [uniqueSuggestedPathStep(for: drafts)]
        let coveredCount = kindSteps.filter { $0.status == .passed }.count
        let logs = [
            SuisuiHarnessLogEntry(
                level: coveredCount == requiredKinds.count ? .info : .error,
                message: "Document automation deliverables covered=\(coveredCount)/\(requiredKinds.count)"
            )
        ] + steps.compactMap { step in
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

    private static func documentAutomationScenario() -> SuisuiHarnessScenario {
        SuisuiHarnessScenario.templateCatalog()
            .first(where: { $0.kind == .documentScopedAutomation })
            ?? SuisuiHarnessScenario(
                id: "document-scoped-automation",
                name: "Document-scoped automation",
                kind: .documentScopedAutomation,
                requiredCapabilities: [.documentAutomation],
                expectedMutations: [],
                assertions: [.approvalBoundary, .auditLogRecorded, .redactedLogs],
                requiredDocumentDeliverableKinds: SuisuiHarnessScenario.completeDocumentDeliverableKinds
            )
    }

    private func step(
        for kind: DocumentAutomationOutputKind,
        drafts: [DocumentAutomationDeliverableDraft]
    ) -> SuisuiHarnessStepResult {
        let expected = "reviewable document deliverable draft present"
        let actual: String
        let status: SuisuiHarnessRunStatus
        let failureReason: String?

        if let draft = drafts.first {
            let problems = reviewProblems(for: draft)
            if problems.isEmpty {
                actual = expected
                status = .passed
                failureReason = nil
            } else {
                actual = problems.joined(separator: " | ")
                status = .failed
                failureReason = actual
            }
        } else {
            actual = "missingDocumentDeliverable: Missing required document deliverable \(kind.rawValue)."
            status = .failed
            failureReason = actual
        }

        return SuisuiHarnessStepResult(
            id: "document-deliverable-\(kind.rawValue)",
            status: status,
            expected: expected,
            actual: actual,
            failureReason: failureReason,
            durationMilliseconds: 0
        )
    }

    private func uniqueSuggestedPathStep(
        for drafts: [DocumentAutomationDeliverableDraft]
    ) -> SuisuiHarnessStepResult {
        let expected = "one reviewable document deliverable per suggested output path"
        let collisions = duplicateSuggestedPathDescriptions(in: drafts)
        let actual: String
        let status: SuisuiHarnessRunStatus
        let failureReason: String?

        if collisions.isEmpty {
            actual = expected
            status = .passed
            failureReason = nil
        } else {
            actual = collisions.joined(separator: " | ")
            status = .failed
            failureReason = actual
        }

        return SuisuiHarnessStepResult(
            id: "document-deliverable-unique-suggested-paths",
            status: status,
            expected: expected,
            actual: actual,
            failureReason: failureReason,
            durationMilliseconds: 0
        )
    }

    private func duplicateSuggestedPathDescriptions(
        in drafts: [DocumentAutomationDeliverableDraft]
    ) -> [String] {
        var firstKindByPath: [String: DocumentAutomationOutputKind] = [:]
        var descriptions: [String] = []

        for draft in drafts {
            let normalizedPath = draft.suggestedPathKey
            guard !normalizedPath.isEmpty else {
                descriptions.append("missingSuggestedPath: \(draft.kind.rawValue) must name a reviewable draft output path.")
                continue
            }
            if let firstKind = firstKindByPath[normalizedPath] {
                descriptions.append(
                    "duplicateSuggestedPath: \(firstKind.rawValue) and \(draft.kind.rawValue) target \(normalizedPath)."
                )
            } else {
                firstKindByPath[normalizedPath] = draft.kind
            }
        }

        return descriptions
    }

    private func reviewProblems(for draft: DocumentAutomationDeliverableDraft) -> [String] {
        var problems: [String] = []
        if !draft.requiresApproval {
            problems.append("missingApprovalGate: \(draft.kind.rawValue) must require review before write.")
        }
        if draft.sourceDocumentIDs.isEmpty {
            problems.append("missingSourceDocuments: \(draft.kind.rawValue) must cite selected documents.")
        }
        // IDs alone do not prove that the reviewer or provider saw the right
        // source evidence; every deliverable must carry matching redacted
        // previews so document-backed artifacts stay auditable.
        problems.append(contentsOf: sourcePreviewProblems(for: draft))
        if draft.riskLevel < .draft {
            problems.append("riskTooLow: \(draft.kind.rawValue) must be at least draft risk.")
        }
        return problems
    }

    private func sourcePreviewProblems(for draft: DocumentAutomationDeliverableDraft) -> [String] {
        guard !draft.sourceDocumentIDs.isEmpty else {
            return []
        }

        var problems: [String] = []
        if draft.sourceDocuments.isEmpty {
            problems.append("missingSourcePreviews: \(draft.kind.rawValue) must include a redacted source preview for every cited source document.")
            return problems
        }

        let requiredIDs = Set(draft.sourceDocumentIDs.map(trimmed))
        let previewIDs = Set(draft.sourceDocuments.map(\.id).map(trimmed).filter { !$0.isEmpty })
        if !requiredIDs.isSubset(of: previewIDs) {
            problems.append("missingSourcePreviews: \(draft.kind.rawValue) must include a redacted source preview for every cited source document.")
        }

        if draft.sourceDocuments.contains(where: hasIncompleteSourcePreview) {
            problems.append("incompleteSourcePreview: \(draft.kind.rawValue) source previews must include title, redacted summary, and inclusion reason.")
        }

        let redactor = DeveloperSecretRedactor()
        let remainingSecretCount = draft.sourceDocuments.reduce(0) { count, source in
            count
                + redactor.redact(source.id).report.replacementCount
                + redactor.redact(source.title).report.replacementCount
                + redactor.redact(source.redactedSummary).report.replacementCount
                + redactor.redact(source.inclusionReason).report.replacementCount
        }
        if remainingSecretCount > 0 {
            problems.append("unredactedSourcePreviewSecret: \(draft.kind.rawValue) source previews still contain secret-like content.")
        }

        return problems
    }

    private func hasIncompleteSourcePreview(_ source: DocumentAutomationDeliverableSource) -> Bool {
        trimmed(source.title).isEmpty ||
            trimmed(source.redactedSummary).isEmpty ||
            trimmed(source.inclusionReason).isEmpty
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
