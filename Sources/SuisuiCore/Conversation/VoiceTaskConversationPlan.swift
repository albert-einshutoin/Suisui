import Foundation

enum VoiceTaskConversationPlan {
    static func reviewOutcome(
        validator: ActionPlanValidator,
        intents: [ConversationTaskIntent],
        originalTranscript: String
    ) -> VoiceTaskConversationOutcome {
        guard !intents.isEmpty else {
            return .blocked(.invalidPlan)
        }
        let actions = intents.enumerated().map { index, intent in
            PlanAction(
                id: "voice-action-\(index + 1)",
                tool: intent.tool,
                arguments: intent.arguments,
                riskLevel: intent.riskLevel
            )
        }
        let riskLevel = intents.map(\.riskLevel).max() ?? .read
        let plan = ActionPlan(
            id: "voice-plan-\(UUID().uuidString.lowercased())",
            userInput: originalTranscript,
            summary: intents.map(\.summary).joined(separator: "; "),
            actions: actions,
            riskLevel: riskLevel,
            requiresApproval: actions.contains { $0.riskLevel >= .write }
        )
        guard validator.validate(plan).isValid else {
            return .blocked(.invalidPlan)
        }
        if actions.allSatisfy({ $0.riskLevel == .read }) {
            return .answer(
                VoiceTaskConversationAnswer(
                    text: plan.summary,
                    source: .localDeterministic
                )
            )
        }
        return .review(plan)
    }

    static func applying(
        target: ConversationResolvedTarget,
        to intents: [ConversationTaskIntent]
    ) -> [ConversationTaskIntent] {
        intents.map { intent in
            var updated = intent
            switch target {
            case .task(let id, _):
                updated.arguments["id"] = .number(Double(id))
            case .project(let id):
                updated.arguments["projectId"] = .number(Double(id))
            }
            return updated
        }
    }

    static func applying(
        clarificationAnswers: [ClarificationSlot: ClarificationValue],
        to intents: [ConversationTaskIntent]
    ) -> [ConversationTaskIntent] {
        intents.map { intent in
            var updated = intent
            for (slot, answer) in clarificationAnswers {
                let key: String
                switch slot {
                case .taskTitle:
                    key = "title"
                case .project:
                    key = "project"
                case .dueDate:
                    key = "dueAt"
                default:
                    key = slot.rawValue
                }
                switch answer {
                case .text(let value):
                    updated.arguments[key] = .string(value)
                case .approval(let approved):
                    updated.arguments[key] = .bool(approved)
                }
            }
            return updated
        }
    }
}
