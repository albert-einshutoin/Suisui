import Foundation

struct TaskAutomationReviewableDocumentDeliverable: Equatable, Sendable {
    var draft: DocumentAutomationDeliverableDraft
    var sourceDocuments: [DocumentAutomationDeliverableSource]
}

struct TaskAutomationDocumentDeliverableReviewPolicy: Sendable {
    func reviewableDeliverables(
        from drafts: [DocumentAutomationDeliverableDraft]
    ) -> [TaskAutomationReviewableDocumentDeliverable] {
        var seenSuggestedPaths = Set<String>()
        var deliverables: [TaskAutomationReviewableDocumentDeliverable] = []
        for draft in drafts where isReviewableDocumentDeliverable(draft) {
            let sourceDocuments = sourceDocumentsBoundToDeclaredIDs(for: draft)
            guard !sourceDocuments.isEmpty else {
                continue
            }
            let normalizedSuggestedPath = draft.suggestedPathKey
            guard !normalizedSuggestedPath.isEmpty, seenSuggestedPaths.insert(normalizedSuggestedPath).inserted else {
                continue
            }
            deliverables.append(
                TaskAutomationReviewableDocumentDeliverable(
                    draft: draft,
                    sourceDocuments: sourceDocuments
                )
            )
        }
        return deliverables
    }

    private func isReviewableDocumentDeliverable(_ draft: DocumentAutomationDeliverableDraft) -> Bool {
        guard draft.requiresApproval, draft.riskLevel == .draft else {
            return false
        }
        switch draft.kind {
        case .preparationChecklist, .draftArtifact, .releaseNotes, .pullRequestPlan:
            return true
        case .taskDraft, .statusChange, .dueDateChange:
            return false
        }
    }

    private func sourceDocumentsBoundToDeclaredIDs(
        for draft: DocumentAutomationDeliverableDraft
    ) -> [DocumentAutomationDeliverableSource] {
        let declaredIDs = Set(draft.sourceDocumentIDs)
        guard !declaredIDs.isEmpty else {
            // Provider prompts need explicit source IDs, not just previews, so
            // future connector or sync callers cannot smuggle unbound document
            // context into a draft output by omitting the cited document set.
            return []
        }
        return draft.sourceDocuments.filter { declaredIDs.contains($0.id) }
    }
}

extension DocumentAutomationDeliverableDraft {
    // Compare proposed outputs without resolving a path or conflating relative and absolute names.
    var suggestedPathKey: String {
        let collapsed = suggestedPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"/+"#, with: "/", options: .regularExpression)
        guard collapsed != "/" else {
            return collapsed
        }
        return (collapsed.hasSuffix("/") ? String(collapsed.dropLast()) : collapsed).lowercased()
    }
}
