import SuisuiCore
import SwiftUI

/// The one place Today answers "what should I do now?". The task in focus and
/// the recommendation share this card, so the next step, its timer, and its
/// actions never compete across several panels.
struct TodayNextActionCard: View {
    let context: TodayAssistantRailContext
    let tasks: [ProjectBoardTask]
    let recommendationChips: [TodayRecommendationChip]
    @ObservedObject var viewModel: TodayFeatureViewModel
    // The timer publishes every second. Observing the session here keeps those
    // updates inside this card instead of redrawing the whole dashboard.
    @ObservedObject var session: TodayFocusSessionStore
    let openInspector: (Int64) -> Void
    /// Moves the keyboard to the shared field at the bottom, optionally with a draft prefix.
    let captureTask: (String?) -> Void

    @State private var durationMinutes = 25
    @State private var focusTaskPendingReplacement: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            header
            if let task {
                HStack(alignment: .top, spacing: SuisuiSpacing.sm) {
                    TaskCompletionButton(
                        isDone: task.status == .done,
                        taskTitle: task.title,
                        identifier: "workflow-task-completion-\(task.id)",
                        action: { viewModel.toggleTaskCompletion(id: task.id) }
                    )
                    summary(for: task)
                }
            } else if isFocusActive {
                Text(stateLabel)
                    .font(.title2.weight(.semibold))
            } else {
                emptySummary
            }
            if isFocusActive {
                focusControls
            } else {
                primaryAction
            }
            if let draft = viewModel.scheduleDraft {
                Text(localizedCount(draft.timeBlocks.count, one: "%d block ready", other: "%d blocks ready"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("today-rail-schedule-draft-status")
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-plan-summary")
        .accessibilityLabel(Text(LocalizedStringKey(heading)))
        .alert(
            "Replace active Focus?",
            isPresented: Binding(
                get: { focusTaskPendingReplacement != nil },
                set: { isPresented in
                    if !isPresented {
                        focusTaskPendingReplacement = nil
                    }
                }
            )
        ) {
            Button("Replace", role: .destructive) {
                guard let taskID = focusTaskPendingReplacement else { return }
                _ = viewModel.startFocusSession(
                    taskID: taskID,
                    durationSeconds: durationMinutes * 60,
                    replaceExisting: true
                )
                focusTaskPendingReplacement = nil
            }
            Button("Cancel", role: .cancel) {
                focusTaskPendingReplacement = nil
            }
        } message: {
            Text("Starting a new Focus ends the active local session. It does not change task status or Calendar.")
        }
        .task {
            _ = session.restore()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                session.tick()
            }
        }
    }

    private var header: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Label(LocalizedStringKey(heading), systemImage: isFocusActive ? "target" : "sparkles")
                .font(.body.weight(.semibold))
                .foregroundStyle(SuisuiBrand.soloBlue)
            Spacer(minLength: SuisuiSpacing.sm)
            if let task {
                actionsMenu(for: task)
            }
        }
    }

    private func summary(for task: ProjectBoardTask) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                Text(task.title)
                    .font(.title.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(task.title)
                // The reason earns its line only while Suisui is suggesting. A
                // task already started needs no argument.
                if context.source == .recommended, !isFocusActive {
                    Text(LocalizedStringKey(context.nextActionReason))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("today-focus-recommendation")

            Text(detailText(for: task))
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("today-rail-task-detail")
        }
    }

    private var emptySummary: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            Text("Nothing is due today")
                .font(.title.weight(.semibold))
            Text("Capture a task, or plan one from your Inbox.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today-focus-recommendation")
    }

    @ViewBuilder
    private var primaryAction: some View {
        if let task, task.status != .done {
            HStack(spacing: SuisuiSpacing.md) {
                Button {
                    startFocus(taskID: task.id)
                } label: {
                    Label("Start Focus", systemImage: "play.fill")
                }
                .buttonStyle(.suisuiPrimary)
                .help(localizedDisplay("Start focusing on %@", task.title))
                .accessibilityIdentifier("today-primary-action")
                .accessibilityLabel("Start Focus")
                .accessibilityValue(task.title)
                .accessibilityHint("Starts local focus without changing task status, Calendar, or Reminders.")

                Picker("Duration", selection: $durationMinutes) {
                    Text("25 min").tag(25)
                    Text("50 min").tag(50)
                    Text("90 min").tag(90)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Duration")
                .accessibilityIdentifier("today-focus-duration")
            }
            .controlSize(.large)
        } else {
            Button {
                captureTask(nil)
            } label: {
                Label("Add Task", systemImage: "plus")
            }
            .buttonStyle(.suisuiPrimary)
            .controlSize(.large)
            .accessibilityIdentifier("today-primary-action")
            .accessibilityHint("Moves to the capture field so you can add a task to your Inbox.")
        }
    }

    private var focusControls: some View {
        HStack(spacing: SuisuiSpacing.md) {
            Text(timeLabel)
                .font(.title.monospacedDigit().weight(.semibold))
                .accessibilityLabel(localizedDisplay("Focus: %@. %@ remaining.", stateLabel, timeLabel))
                .accessibilityIdentifier("today-focus-remaining")
            if session.record.state == .paused {
                Button("Resume") { _ = session.resume() }
                    .buttonStyle(.suisuiPrimary)
                    .accessibilityIdentifier("today-focus-resume")
            } else {
                Button("Pause") { _ = session.pause() }
                    .buttonStyle(.suisuiSecondary)
                    .accessibilityIdentifier("today-focus-pause")
            }
            Button("End Focus") { _ = session.end() }
                .buttonStyle(.suisuiSecondary)
                .accessibilityIdentifier("today-focus-end")
        }
        .controlSize(.large)
    }

    private func actionsMenu(for task: ProjectBoardTask) -> some View {
        Menu {
            Button {
                openInspector(task.id)
            } label: {
                Label("Edit", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("today-rail-edit-task")
            .accessibilityHint("Opens the selected task in the inspector for manual edits.")

            Button {
                captureTask(localizedDisplay("Subtask for %@: ", task.title))
            } label: {
                Label("Add Subtask", systemImage: "checklist")
            }
            .accessibilityIdentifier("today-rail-add-subtask")
            .accessibilityHint("Prefills the Today command field for a local subtask draft.")

            Button {
                _ = viewModel.prepareTodayScheduleDraft(prioritizing: task.id)
            } label: {
                Label("Schedule Block", systemImage: "calendar.badge.clock")
            }
            .accessibilityIdentifier("today-rail-schedule-block")
            .accessibilityHint("Creates a local schedule draft without writing Calendar.")

            Button {
                viewModel.enqueueTodayReminderDraft(for: task.id)
            } label: {
                Label("Add Reminder Draft", systemImage: "bell.badge")
            }
            .accessibilityIdentifier("today-rail-reminder-draft")
            .accessibilityHint("Queues a Reminders draft for approval before any external write.")

            let alternatives = recommendationChips.filter { $0.taskID != task.id }
            if !alternatives.isEmpty {
                Section("Start Something Else") {
                    ForEach(alternatives) { chip in
                        Button {
                            startFocus(taskID: chip.taskID)
                        } label: {
                            Label("\(localizedDisplay(chip.title)): \(chip.taskTitle)", systemImage: chip.systemImage)
                        }
                        .accessibilityIdentifier("today-suggestion-chip-\(chip.kind.rawValue)")
                        .accessibilityHint("Starts this alternative local focus without changing task status.")
                    }
                }
            }
        } label: {
            Text("More")
        }
        .controlSize(.small)
        .fixedSize()
        .help("Task actions…")
        .accessibilityIdentifier("today-rail-actions-menu")
        .accessibilityLabel("Task actions…")
        .accessibilityHint("Opens edit, subtask, schedule, and reminder draft actions for this task.")
    }

    private var isFocusActive: Bool {
        session.record.state == .running || session.record.state == .paused
    }

    /// An active timer always names its own task. The board context can already
    /// point elsewhere, for example after the focused task was completed.
    private var task: ProjectBoardTask? {
        guard isFocusActive else { return context.task }
        return tasks.first { $0.id == session.record.taskID }
    }

    private var heading: String {
        if isFocusActive { return stateKey }
        return "Up Next"
    }

    private var stateKey: String {
        switch session.record.state {
        case .idle: "Ready to focus"
        case .running: "Focus in progress"
        case .paused: "Focus paused"
        case .completed: "Focus complete"
        }
    }

    private var stateLabel: String {
        localizedDisplay(stateKey)
    }

    private var timeLabel: String {
        let remaining = max(0, session.record.durationSeconds - session.elapsedSeconds)
        return String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    private func detailText(for task: ProjectBoardTask) -> String {
        [
            viewModel.projectTitle(for: task),
            localizedDisplay(task.priority.label),
            task.todayDueDisplayLabel(locale: localizedDisplayLocale()),
            task.id == context.task?.id ? context.nextBlockLabel : nil
        ]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    private func startFocus(taskID: Int64) {
        if case .failure(.requiresReplacement) = viewModel.startFocusSession(
            taskID: taskID,
            durationSeconds: durationMinutes * 60
        ) {
            focusTaskPendingReplacement = taskID
        }
    }
}
