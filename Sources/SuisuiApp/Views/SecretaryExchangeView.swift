import SuisuiCore
import SwiftUI

/// Where a reply can take the person. Absent outside the board, and then the
/// reply still says what happened but offers no way there.
struct SecretaryReplyActions {
    let openToday: @MainActor () -> Void
    let openInbox: @MainActor () -> Void
    let openSettings: @MainActor () -> Void
    /// False when the board could not save the words.
    let addToInbox: @MainActor (String) -> Bool
    /// The task as it is now, so an answer never shows a date that has moved.
    let task: @MainActor (Int64) -> ProjectBoardTask?
    let openTask: @MainActor (Int64) -> Void
}

private struct SecretaryReplyActionsKey: EnvironmentKey {
    static let defaultValue: SecretaryReplyActions? = nil
}

extension EnvironmentValues {
    var secretaryReplyActions: SecretaryReplyActions? {
        get { self[SecretaryReplyActionsKey.self] }
        set { self[SecretaryReplyActionsKey.self] = newValue }
    }
}

/// The side and the fill say who is speaking; the name is still read aloud.
struct SecretaryBubble: View {
    enum Speaker {
        case person
        case suisui

        var name: LocalizedStringKey {
            switch self {
            case .person: "You"
            case .suisui: "Suisui"
            }
        }
    }

    let speaker: Speaker
    let text: String

    private static let inset: CGFloat = 56

    var body: some View {
        Text(verbatim: text)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(.horizontal, SuisuiSpacing.lg)
            .padding(.vertical, SuisuiSpacing.md)
            .background(
                speaker == .person ? SuisuiSurface.elevatedSelection : SuisuiSurface.groupedContent,
                in: RoundedRectangle(cornerRadius: SuisuiRadius.card)
            )
            .padding(speaker == .person ? .leading : .trailing, Self.inset)
            .frame(maxWidth: .infinity, alignment: speaker == .person ? .trailing : .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(speaker.name)
            .accessibilityValue(Text(verbatim: text))
    }
}

/// One request, whatever had to be asked about it, and the reply.
struct SecretaryExchangeView: View {
    let exchange: SecretaryExchange
    /// Only the newest reply can still be acted on. Buttons on older ones would
    /// point at things that have moved since.
    let isLatest: Bool
    let onOpenReview: (String) -> Void
    let onTryAgain: () -> Void
    let onRewrite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            if !exchange.text.isEmpty {
                SecretaryBubble(speaker: .person, text: exchange.text)
            }
            ForEach(Array(exchange.followUps.enumerated()), id: \.offset) { _, followUp in
                SecretaryBubble(speaker: .suisui, text: localizedSettingsDisplay(followUp.question))
                SecretaryBubble(speaker: .person, text: followUp.answer)
            }
            if let reply = exchange.reply {
                SecretaryReplyView(
                    reply: reply,
                    request: exchange,
                    isLatest: isLatest,
                    onOpenReview: onOpenReview,
                    onTryAgain: onTryAgain,
                    onRewrite: onRewrite
                )
            }
        }
    }
}

private struct SecretaryReplyView: View {
    let reply: SecretaryReply
    let request: SecretaryExchange
    let isLatest: Bool
    let onOpenReview: (String) -> Void
    let onTryAgain: () -> Void
    let onRewrite: () -> Void
    @Environment(\.secretaryReplyActions) private var actions
    @State private var isInInbox = false
    @State private var showsEveryTask = false

    /// Short enough to read at a glance. The rest is one press away.
    private static let visibleTaskCount = 8

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            switch reply {
            case .dayPlan:
                message("Your plan for the day is ready on Today. Anything I suggest changing waits for your OK there.")
                nextSteps {
                    if let actions {
                        Button("See Today", action: actions.openToday)
                            .buttonStyle(.suisuiPrimary)
                            .accessibilityIdentifier("voice-conversation-open-today")
                    }
                }
            case .inboxTriage(let action):
                message(action == .open ? "Here is what is waiting in your Inbox." : "I passed this on to your Inbox.")
                nextSteps {
                    if let actions {
                        Button("Open Inbox", action: actions.openInbox)
                            .buttonStyle(.suisuiPrimary)
                            .accessibilityIdentifier("voice-conversation-open-inbox")
                    }
                }
            case .proposal(let itemID, let summary, let steps):
                proposal(itemID: itemID, summary: summary, steps: steps)
            case .answer(let text, let items, let basis):
                answer(text: text, items: items, basis: basis)
            case .notUnderstood(let needsProvider):
                message("I couldn't tell what to do with this.")
                message(
                    needsProvider
                        ? "Connect an AI provider and I can take on requests like this."
                        : "Try other words, or keep it in your Inbox for later."
                )
                .foregroundStyle(.secondary)
                nextSteps {
                    if needsProvider { settingsButton }
                    inboxButton
                    rewriteButton
                }
            case .failed(let text, let recovery):
                Label(localizedSettingsDisplay(text), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(SuisuiTone.attention.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voice-conversation-failed")
                nextSteps {
                    if recovery == .openSettings {
                        settingsButton
                    } else if request.canTryAgain {
                        Button("Try Again", action: onTryAgain)
                            .buttonStyle(.suisuiPrimary)
                            .accessibilityIdentifier("voice-conversation-try-again")
                    }
                    inboxButton
                    rewriteButton
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suisui")
        .accessibilityIdentifier("voice-conversation-reply")
    }

    private func message(_ key: LocalizedStringKey) -> some View {
        Text(key).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func nextSteps(@ViewBuilder _ buttons: () -> some View) -> some View {
        if isLatest {
            let buttons = buttons()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SuisuiSpacing.sm) { buttons }
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) { buttons }
            }
            .padding(.top, SuisuiSpacing.xs)
        }
    }

    @ViewBuilder
    private var settingsButton: some View {
        if let actions {
            Button("Open Settings", action: actions.openSettings)
                .buttonStyle(.suisuiPrimary)
                .accessibilityIdentifier("voice-conversation-open-settings")
        }
    }

    @ViewBuilder
    private var inboxButton: some View {
        if isInInbox {
            Label("Added to your Inbox", systemImage: "checkmark")
                .foregroundStyle(.secondary)
        } else if let actions, request.canTryAgain {
            Button("Add to Inbox") {
                isInInbox = actions.addToInbox(request.text)
            }
            .buttonStyle(.suisuiSecondary)
            .accessibilityIdentifier("voice-conversation-add-to-inbox")
        }
    }

    @ViewBuilder
    private var rewriteButton: some View {
        if request.canTryAgain {
            Button("Reword", action: onRewrite)
                .buttonStyle(.suisuiSecondary)
                .accessibilityHint("Puts these words back in the field below. Nothing is sent.")
                .accessibilityIdentifier("voice-conversation-rewrite")
        }
    }

    /// The proposal is decided in Review. This card only leads there, so the
    /// conversation can never become a second way to run something.
    private func proposal(itemID: String, summary: String, steps: [SecretaryReply.Step]) -> some View {
        // One change is named by what it is about. Several need the sentence
        // that covers them all.
        let only = steps.count == 1 ? steps.first : nil
        return VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("Proposal")
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
            Text(verbatim: only?.title ?? localizedSettingsDisplay(summary))
                .font(SuisuiTypography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                VStack(alignment: .leading, spacing: 2) {
                    Label(localizedActionTool(step.tool), systemImage: "arrow.right.circle")
                    if only == nil, let title = step.title {
                        Text(verbatim: title).foregroundStyle(.primary)
                    }
                    if let date = step.date {
                        Label(localizedReviewFieldValue(date), systemImage: "calendar")
                    }
                }
                .foregroundStyle(.secondary)
            }
            if isLatest {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    Button("Check and Decide") { onOpenReview(itemID) }
                        .buttonStyle(.suisuiPrimary)
                        .accessibilityHint("Opens this proposal so you can approve or reject it. Nothing runs yet.")
                        .accessibilityIdentifier("voice-conversation-open-assistant-queue")
                }
                .padding(.top, SuisuiSpacing.xs)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("voice-conversation-queue-handoff")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-proposal")
    }

    private func answer(
        text: String,
        items: [VoiceTaskConversationAnswerItem],
        basis: SecretaryReply.AnswerBasis
    ) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text(verbatim: headline(text: text, items: items, basis: basis))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    ForEach(showsEveryTask ? items[...] : items.prefix(Self.visibleTaskCount), id: \.id, content: answerRow)
                    if !showsEveryTask, items.count > Self.visibleTaskCount {
                        Button("Show All") { showsEveryTask = true }
                            .buttonStyle(.suisuiSecondary)
                            .accessibilityIdentifier("voice-conversation-answer-show-all")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("voice-conversation-task-list-answer")
            }
            Text(verbatim: basisText(basis))
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("voice-conversation-answer-basis")
        }
    }

    /// Answers from this Mac carry the whole list as text so it can be read
    /// aloud. On screen the list is already below, so this only counts it.
    private func headline(
        text: String,
        items: [VoiceTaskConversationAnswerItem],
        basis: SecretaryReply.AnswerBasis
    ) -> String {
        guard basis == .thisMac else { return text }
        return items.isEmpty
            ? localizedSettingsDisplay(text)
            : localizedCount(items.count, one: "I found %d task.", other: "I found %d tasks.")
    }

    @ViewBuilder
    private func answerRow(_ item: VoiceTaskConversationAnswerItem) -> some View {
        if let actions, let task = item.taskID.flatMap(actions.task) {
            Button { actions.openTask(task.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: task.title)
                            .multilineTextAlignment(.leading)
                        if let due = localizedTaskDueLabel(task) {
                            Text(verbatim: due)
                                .font(SuisuiTypography.compactLabel)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(SuisuiTypography.compactLabel)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the details of this task.")
            .accessibilityIdentifier("voice-conversation-answer-task-\(task.id)")
        } else {
            Text(verbatim: item.label).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func basisText(_ basis: SecretaryReply.AnswerBasis) -> String {
        switch basis {
        case .thisMac:
            localizedDisplay("Worked out on this Mac")
        case .provider(let id, let contextCount):
            localizedDisplay(
                "Answered by %@ · Related items it read: %lld",
                LLMProviderCatalog.entry(forRuntimeProviderID: id)?.displayName ?? id,
                contextCount
            )
        }
    }
}
