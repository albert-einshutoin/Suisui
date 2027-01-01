import SuisuiCore
import SwiftUI

/// What is waiting for an answer, one question at a time. Nobody has to open
/// three screens, or read a long list, to find out what Suisui needs from them.
struct TodayDecisionDeckView: View {
    let deck: TodayDecisionDeck
    @ObservedObject var viewModel: TodayFeatureViewModel
    /// Approval cards keep their own editing state against the board.
    let board: ProjectBoardViewModel
    let skip: (TodayDecisionDeck.Card) -> Void

    private enum Answer {
        case missed
        case inbox
    }

    @State private var showsAll = false
    @State private var lastAnswer: Answer?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visibleCards: [TodayDecisionDeck.Card] {
        showsAll ? deck.cards : Array(deck.cards.prefix(1))
    }

    var body: some View {
        if !deck.isEmpty || lastAnswer != nil || stateErrorMessage != nil {
            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                if deck.isEmpty {
                    Label("Everything is answered", systemImage: "checkmark.circle")
                        .font(SuisuiTypography.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("today-deck-empty")
                } else {
                    header
                    ForEach(visibleCards) { card in
                        cardView(card)
                            .transition(.opacity)
                    }
                }
                if let stateErrorMessage {
                    Label(stateErrorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(SuisuiTone.danger.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("catch-up-state-error")
                }
                lastAnswerLine
            }
            .animation(SuisuiMotion.animation(reduceMotion: reduceMotion), value: deck.cards.map(\.id))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(deck.containsMissedWork ? "today-catch-up-section" : "today-decision-deck")
            .accessibilityLabel("Waiting for your answer")
            .accessibilityValue(localizedDisplay("%d left", deck.count))
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
            Text("Waiting for your answer")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: localizedDisplay("%d left", deck.count))
                .font(SuisuiTypography.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("today-deck-count")
            Spacer(minLength: SuisuiSpacing.sm)
            if deck.count > 1 {
                if !showsAll, let first = deck.cards.first {
                    Button("Skip") { skip(first) }
                        .accessibilityIdentifier("today-deck-skip")
                        .accessibilityHint("Moves this question to the back without answering it.")
                }
                Button(showsAll ? "One at a Time" : "Show All") { showsAll.toggle() }
                    .accessibilityIdentifier("today-deck-show-all")
            }
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func cardView(_ card: TodayDecisionDeck.Card) -> some View {
        switch card {
        case .approval(let row):
            AssistantQueueRow(
                row: row,
                viewModel: board,
                showsSelection: false,
                focusWorkflowControls: {}
            )
        case .missed(let item):
            MissedTaskCard(item: item, viewModel: viewModel) { lastAnswer = .missed }
        case .inbox(let task):
            InboxTaskCard(task: task, source: board.inboxTriageSummary(for: task).sourceLabel, viewModel: viewModel) {
                lastAnswer = .inbox
            }
        }
    }

    private var stateErrorMessage: String? { viewModel.missedTaskReview.stateErrorMessage }

    /// What the last answer did, with the way back where the mistake was made.
    @ViewBuilder
    private var lastAnswerLine: some View {
        switch lastAnswer {
        case .inbox:
            if let feedback = viewModel.inboxFeedback {
                HStack(spacing: SuisuiSpacing.sm) {
                    Label(feedback.message, systemImage: feedback.systemImage)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if feedback.canUndo {
                        Button("Undo") { viewModel.undoInboxAnswer() }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("today-deck-undo")
                            .accessibilityHint("Restores the last classified Inbox item when possible.")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("today-deck-feedback")
            }
        case .missed:
            if let feedback = viewModel.commandFeedback {
                Label(feedback, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("today-deck-feedback")
            }
        case nil:
            EmptyView()
        }
    }
}

/// The shape every question shares: what kind it is, the thing itself, one
/// supporting line, and the answers underneath.
private struct TodayQuestionCard<Actions: View>: View {
    let kind: LocalizedStringKey
    let systemImage: String
    let title: String
    let detail: String
    let isLate: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                Label(kind, systemImage: systemImage)
                    .font(SuisuiTypography.metadata.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(verbatim: title)
                    .font(SuisuiTypography.cardTitle)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(title)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(SuisuiTypography.body)
                        .foregroundStyle(isLate ? SuisuiTone.danger.color : SuisuiTone.neutral.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            // Answers stay on one line while they fit and stack before any of
            // them is truncated.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SuisuiSpacing.sm) { actions }
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) { actions }
            }
            .buttonStyle(.suisuiSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityElement(children: .contain)
    }
}

private struct MissedTaskCard: View {
    let item: MissedTaskReviewItem
    let viewModel: TodayFeatureViewModel
    let didAnswer: () -> Void

    var body: some View {
        TodayQuestionCard(
            kind: kind,
            systemImage: "clock.arrow.circlepath",
            title: item.task.title,
            detail: supportingLine,
            isLate: item.reasons.contains(.overdue)
        ) {
            Button("Do It Today") { answer(viewModel.rescheduleMissedTaskForToday(id: item.task.id)) }
                .accessibilityIdentifier("catch-up-missed-reschedule-\(item.task.id)")
                .accessibilityHint("Reschedules this local task for today without writing external Calendar.")
            Button("Already Done") { answer(viewModel.completeMissedTask(id: item.task.id)) }
                .accessibilityIdentifier("catch-up-missed-complete-\(item.task.id)")
                .accessibilityHint("Completes this local task and removes it from the missed queue.")
            Button("Later") { answer(viewModel.deferMissedTaskForLater(id: item.task.id)) }
                .accessibilityIdentifier("catch-up-missed-defer-\(item.task.id)")
                .accessibilityHint("Marks this local task reviewed for today without changing its task fields.")
        }
        .accessibilityIdentifier("catch-up-missed-review-row-\(item.task.id)")
    }

    /// Only late, stuck, and forgotten work is asked about, in that order.
    private var leadingReason: MissedTaskReviewReason? {
        [.overdue, .blocked, .stale].first(where: item.reasons.contains)
    }

    private var kind: LocalizedStringKey {
        switch leadingReason {
        case .blocked: "Stuck"
        case .stale: "Untouched for a while"
        default: "Past its date"
        }
    }

    private func answer(_ act: @autoclosure () -> Void) {
        act()
        didAnswer()
    }

    /// Why it is here first, then where it belongs. The due label already says
    /// when a task is late or due today, so those reasons are not repeated.
    private var supportingLine: String {
        var parts = item.reasons
            .filter { $0 != leadingReason }
            .filter { item.task.dueAt == nil || ($0 != .overdue && $0 != .dueToday) }
            .map { localizedDisplay($0.title) }
        if let dueAndRepeat = item.task.suisuiSupportingLine {
            parts.insert(dueAndRepeat, at: 0)
        }
        parts.append(item.projectTitle)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct InboxTaskCard: View {
    let task: ProjectBoardTask
    let source: String
    let viewModel: TodayFeatureViewModel
    let didAnswer: () -> Void

    var body: some View {
        TodayQuestionCard(
            kind: "From your Inbox",
            systemImage: "tray",
            title: task.title,
            detail: [localizedDisplay(source), task.suisuiSupportingLine].compactMap { $0 }.joined(separator: " · "),
            isLate: false
        ) {
            Button("Do It Today") { answer(.today) }
                .accessibilityIdentifier("today-inbox-today-\(task.id)")
                .accessibilityHint("Plans the selected Inbox item for today.")
            Button("Later") { answer(.later) }
                .accessibilityIdentifier("today-inbox-later-\(task.id)")
                .accessibilityHint("Hides the selected Inbox item until tomorrow at 9:00.")
            Button("Keep as a Task") { answer(.keepAsTask) }
                .accessibilityIdentifier("today-inbox-keep-\(task.id)")
                .accessibilityHint("Classifies the selected Inbox item as a task in the local database.")
            if !viewModel.inboxDestinations.isEmpty {
                Menu("Move to Project") {
                    ForEach(viewModel.inboxDestinations) { project in
                        Button(project.title) { answer(.move(projectID: project.id)) }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("today-inbox-move-\(task.id)")
                .accessibilityHint("Files the selected Inbox item under an existing project.")
            }
        }
        .accessibilityIdentifier("today-inbox-card-\(task.id)")
    }

    private func answer(_ answer: InboxAnswer) {
        viewModel.answerInboxTask(id: task.id, with: answer)
        didAnswer()
    }
}
