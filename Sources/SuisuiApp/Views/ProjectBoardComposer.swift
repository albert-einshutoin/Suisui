import AppKit
import SuisuiCore
import SwiftUI

/// What the person is writing, kept outside the views so a rebuilt split-view
/// column or a change of destination never throws away half-typed text.
@MainActor
final class SuisuiComposerModel: ObservableObject {
    struct Confirmation: Equatable, Identifiable {
        let id = UUID()
        let message: String
        let offersInbox: Bool
        /// Set when the new item still has no day, so it can join today.
        let schedulableTaskID: Int64?
    }

    @Published var capture = QuickCaptureDraft()
    @Published var confirmation: Confirmation?
    @Published private(set) var focusRequest = 0
    private var hasPendingFocus = false

    /// Puts the cursor in the field, optionally starting from a prepared phrase.
    func compose(_ draft: String? = nil) {
        if let draft {
            capture = QuickCaptureDraft(input: draft)
        }
        hasPendingFocus = true
        focusRequest += 1
    }

    /// True once per request: a rebuilt field must not steal focus again.
    func takePendingFocus() -> Bool {
        defer { hasPendingFocus = false }
        return hasPendingFocus
    }
}

private struct SuisuiComposeTaskKey: EnvironmentKey {
    static let defaultValue: @MainActor (String?) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Starts writing in the shared field. Screens use this instead of owning
    /// another text field for the same job.
    var suisuiComposeTask: @MainActor (String?) -> Void {
        get { self[SuisuiComposeTaskKey.self] }
        set { self[SuisuiComposeTaskKey.self] = newValue }
    }
}

/// The one place to write, in the same spot on every screen: a note, a question
/// or a request. The highlighted button says what Return will do.
///
/// Notes go to the Inbox, except on a project screen where they join that
/// project. Nothing here changes tasks that are already planned; what Suisui
/// prepares from a request still waits for the person's OK.
struct SuisuiComposer: View {
    enum Place: Equatable {
        case today
        case inbox
        case project(id: Int64, title: String)
        case other

        fileprivate var fieldIdentifier: String {
            switch self {
            case .today: "today-command-capture-field"
            case .inbox: "inbox-quick-add-title"
            case .project, .other: "composer-field"
            }
        }

        fileprivate var addIdentifier: String {
            switch self {
            case .today: "today-command-add"
            case .inbox: "inbox-quick-add-button"
            case .project, .other: "composer-add"
            }
        }

        fileprivate var previewPrefix: String {
            switch self {
            case .today: "today-command"
            case .inbox: "inbox-quick-add"
            case .project, .other: "composer"
            }
        }

        fileprivate var feedbackIdentifier: String {
            self == .today ? "today-command-feedback" : "composer-feedback"
        }
    }

    let place: Place
    @ObservedObject var model: SuisuiComposerModel
    @ObservedObject var viewModel: ProjectBoardViewModel
    var onOpenInbox: () -> Void = {}
    var onTalk: (() -> Void)?
    /// Hands the words to the conversation. Without it the field only adds.
    var onAsk: ((String) -> Void)?
    /// Whether the page above puts a supporting column beside its main one.
    var spansRail = true

    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.suisuiWidthClass) private var widthClass

    private static let fieldHeight: CGFloat = 48
    private static let confirmationDuration: Duration = .seconds(8)

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if let confirmation = model.confirmation {
                confirmationRow(confirmation)
            }
            // A date belongs to a to-do; a request is read by Suisui itself.
            if model.capture.dueDate != nil, suggestedIntent == .add {
                QuickCaptureDatePreview(
                    capture: $model.capture,
                    accessibilityPrefix: place.previewPrefix
                )
            }
            HStack(spacing: SuisuiSpacing.sm) {
                field
                if let onTalk {
                    Button(action: onTalk) {
                        Label("Talk", systemImage: "mic.fill")
                    }
                    .controlSize(.large)
                    .help("Talk to the secretary instead of typing")
                    .accessibilityIdentifier("composer-talk")
                }
            }
        }
        .padding(.top, SuisuiSpacing.sm)
        .padding(.bottom, SuisuiSpacing.lg)
        .suisuiPageColumn(spansRail: spansRail && widthClass == .wide)
        .animation(SuisuiMotion.animation(reduceMotion: reduceMotion), value: model.confirmation)
        .task(id: model.focusRequest) {
            guard model.takePendingFocus() else { return }
            isFocused = true
        }
        .task(id: model.confirmation?.id) {
            guard let shown = model.confirmation else { return }
            try? await Task.sleep(for: Self.confirmationDuration)
            if !Task.isCancelled, model.confirmation?.id == shown.id {
                model.confirmation = nil
            }
        }
    }

    private var field: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            TextField("", text: $model.capture.input, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .font(SuisuiTypography.body)
                .focused($isFocused)
                .onSubmit { perform(suggestedIntent) }
                .accessibilityIdentifier(place.fieldIdentifier)
                .accessibilityLabel(prompt)
                .accessibilityHint(
                    suggestedIntent == .ask
                        ? "Press Return to ask Suisui. Nothing changes until you say OK."
                        : "Press Return to add. Tasks already planned stay as they are."
                )
            if place == .today, trimmedInput.isEmpty {
                starterMenu
            }
            actionButton(.add)
            if onAsk != nil, !trimmedInput.isEmpty {
                actionButton(.ask)
            }
        }
        .padding(.leading, SuisuiSpacing.lg)
        .padding(.trailing, SuisuiSpacing.xs + 2)
        .frame(minHeight: Self.fieldHeight)
        .background(SuisuiSurface.groupedContent, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                isFocused ? SuisuiBrand.soloBlue : SuisuiBorder.subtle,
                lineWidth: isFocused ? 2 : 1
            )
        }
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }

    /// The two buttons never trade places; only the highlight moves, so the
    /// hand learns one spot for each.
    @ViewBuilder
    private func actionButton(_ intent: ComposerIntent) -> some View {
        let button = Group {
            switch intent {
            case .add: addButton
            case .ask: askButton
            }
        }
        if canSubmit, suggestedIntent == intent {
            button
                .buttonStyle(.suisuiPrimary)
                .help("Press Return")
        } else if canSubmit, isFocused {
            button
                .buttonStyle(.suisuiSecondary)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Press Command-Return")
        } else {
            button.buttonStyle(.suisuiSecondary)
        }
    }

    private var addButton: some View {
        // Never disabled: pressing it while empty shows where to type, which
        // explains more than a greyed-out button does.
        Button(action: add) {
            Label("Add", systemImage: "plus")
        }
        .accessibilityIdentifier(place.addIdentifier)
        .accessibilityLabel(addLabel)
    }

    private var askButton: some View {
        Button(action: ask) {
            Label("Ask or Request", systemImage: "sparkles")
        }
        .accessibilityLabel("Ask Suisui")
        .accessibilityHint("Nothing changes until you say OK.")
        .accessibilityIdentifier("composer-ask")
    }

    private var starterMenu: some View {
        Menu {
            Button("Plan Tomorrow", systemImage: "calendar.badge.plus") {
                model.compose(localizedDisplay("Plan tomorrow: "))
            }
            .accessibilityIdentifier("today-common-chip-plan-tomorrow")
            Button("Prepare Meeting", systemImage: "person.2") {
                model.compose(localizedDisplay("Prepare meeting: "))
            }
            .accessibilityIdentifier("today-common-chip-prepare-meeting")
            Button("Draft Reply", systemImage: "arrowshape.turn.up.left") {
                model.compose(localizedDisplay("Draft reply: "))
            }
            .accessibilityIdentifier("today-common-chip-draft-reply")
        } label: {
            Text("Examples")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Start from a common phrase")
        .accessibilityIdentifier("today-secondary-actions-menu")
        .accessibilityLabel("Start from a common phrase")
    }

    private func confirmationRow(_ confirmation: SuisuiComposerModel.Confirmation) -> some View {
        HStack(spacing: SuisuiSpacing.lg) {
            Label(confirmation.message, systemImage: "checkmark.circle.fill")
                .font(SuisuiTypography.metadata)
                .foregroundStyle(SuisuiTone.positive.color)
                .lineLimit(2)
                .accessibilityIdentifier(place.feedbackIdentifier)
            if confirmation.offersInbox, place != .inbox {
                Button("Open Inbox", action: onOpenInbox)
                    .buttonStyle(.link)
                    .accessibilityIdentifier("composer-open-inbox")
            }
            if let taskID = confirmation.schedulableTaskID {
                Button("Do Today") {
                    viewModel.answerInboxTask(id: taskID, with: .today)
                    model.confirmation = nil
                }
                .buttonStyle(.link)
                .accessibilityIdentifier("composer-do-today")
            }
        }
        .transition(.opacity)
    }

    private var prompt: String {
        switch place {
        case .project(_, let title):
            localizedDisplay("Add a task to %@", title)
        case .today, .inbox, .other:
            onAsk == nil
                ? localizedDisplay("What do you need to do?")
                : localizedDisplay("Write a to-do, or ask Suisui")
        }
    }

    private var addLabel: String {
        switch place {
        case .project(_, let title):
            localizedDisplay("Add a task to %@", title)
        case .today, .inbox, .other:
            localizedDisplay("Add to Inbox")
        }
    }

    private var trimmedInput: String {
        model.capture.input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestedIntent: ComposerIntent {
        onAsk == nil ? .add : ComposerIntent.suggested(for: trimmedInput)
    }

    private var canSubmit: Bool {
        // Prepared phrases end in a colon on purpose: they are not a task until
        // the person finishes the sentence.
        !model.capture.draft.title.isEmpty && !trimmedInput.hasSuffix(":") && !trimmedInput.hasSuffix("：")
    }

    private func perform(_ intent: ComposerIntent) {
        switch intent {
        case .add: add()
        case .ask: ask()
        }
    }

    private func ask() {
        guard canSubmit, let onAsk else {
            isFocused = true
            return
        }
        let request = trimmedInput
        model.capture = QuickCaptureDraft()
        model.confirmation = nil
        onAsk(request)
    }

    private func add() {
        guard canSubmit else {
            isFocused = true
            return
        }
        let draft = model.capture.draft
        let previousProjectID = viewModel.selectedProjectID
        let previousTaskID = viewModel.selectedTaskID

        let added: ProjectBoardTask?
        if case .project(let id, _) = place {
            added = viewModel.createTask(
                title: draft.title,
                detail: draft.detail,
                projectID: id,
                priority: draft.priority,
                dueAt: draft.dueAt
            )
        } else {
            added = viewModel.createInboxTask(draft)
        }
        isFocused = true
        // The board reports the failure itself; the words stay for another try.
        guard let added else { return }

        if place != .inbox {
            // Adding is a side note here. Selecting the new item would swap the
            // open details, or the whole project, away from the current work.
            viewModel.selectedProjectID = previousProjectID
            viewModel.selectedTaskID = previousTaskID
        }
        model.capture = QuickCaptureDraft()
        let joinsProject = if case .project = place { true } else { false }
        let message = joinsProject
            ? localizedDisplay("Added “%@”", added.title)
            : localizedDisplay("Added “%@” to your Inbox", added.title)
        model.confirmation = .init(
            message: message,
            offersInbox: !joinsProject,
            schedulableTaskID: joinsProject || draft.dueAt != nil ? nil : added.id
        )
        AccessibilityNotification.Announcement(message).post()
    }
}
