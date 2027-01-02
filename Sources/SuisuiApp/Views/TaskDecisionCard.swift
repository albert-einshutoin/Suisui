import Foundation
import SuisuiCore
import SwiftUI

func reviewLabel(_ key: String, _ arguments: CVarArg...) -> String {
    let locale = localizedDisplayLocale()
    let language: AppLanguagePreference = locale.language.languageCode?.identifier == "ja" ? .japanese : .english
    let format = localizedDisplayBundle(for: language)?.localizedString(forKey: key, value: key, table: "TaskReview") ?? key
    return arguments.isEmpty ? format : String(format: format, locale: locale, arguments: arguments)
}

struct TaskDecisionCard: View {
    let task: ProjectBoardTask
    let viewModel: ProjectBoardViewModel
    let editable: Bool
    @AppStorage("suisui.publicAlphaMeasurementEnabled") private var measurementEnabled = false
    @AppStorage("suisui.measureTaskReview") private var timingEnabled = false
    private var canMeasure: Bool {
        measurementEnabled && timingEnabled && DeadlineWatcherRuntime.isLiveSession(
            environment: ProcessInfo.processInfo.environment, bundleIdentifier: Bundle.main.bundleIdentifier)
    }
    @Environment(\.controlActiveState) private var activity
    @State private var review: TaskDecisionReview?
    @State private var editing = false
    @State private var selected: TaskDecisionReview.Choice?
    @State private var started: ContinuousClock.Instant?
    @State private var busy = false
    @State private var failed = false
    @State private var generation = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if failed {
                Text(reviewLabel("Reload the task before reviewing again."))
                Button(reviewLabel("Retry")) { load() }
            } else if let review {
                if editing {
                    Text(reviewLabel(review.choice == nil ? "What should we check first?" : "Review saved priorities"))
                        .font(.headline)
                    ForEach([TaskDecisionReview.Choice.scope, .schedule], id: \.self) { option in
                        Button {
                            selected = option
                        } label: {
                            Label(label(option), systemImage: selected == option ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == option ? .isSelected : [])
                        .accessibilityIdentifier("task-review-" + option.rawValue)
                    }
                    Text(reviewLabel("This saves a review order, never permission to run."))
                        .font(.caption).foregroundStyle(.secondary)
                    Button(reviewLabel("Save review")) { save() }
                        .disabled(selected == nil)
                        .accessibilityIdentifier("task-review-save")
                } else if editable {
                    if let choice = review.choice {
                        Label(label(choice), systemImage: "checkmark.circle").font(.headline)
                        let detail = task.detail.isEmpty ? reviewLabel("Clarify the expected result") : task.detail
                        let due = task.dueLabel ?? reviewLabel("Check whether a deadline is needed")
                        let items = choice == .scope ? [detail, due] : [due, detail]
                        Text("1. \(items[0])\n2. \(items[1])").lineLimit(4)
                    }
                    Button {
                        load(begin: true)
                    } label: {
                        Label(reviewLabel(review.choice == nil ? "Review priorities" : "Review saved priorities"),
                              systemImage: "list.number")
                    }
                    .accessibilityIdentifier("task-review-open")
                }
                if let notice = review.notice {
                    reminder(notice)
                }
                if !review.history.isEmpty {
                    DisclosureGroup(reviewLabel("Recent decisions")) {
                        ForEach(review.history) { entry in
                            VStack(alignment: .leading) {
                                Text(label(entry.choice))
                                Text(entry.decided, format: .dateTime.month().day().hour().minute())
                                    .foregroundStyle(.secondary)
                                if let delta = entry.savedMS {
                                    Text(reviewLabel("First review minus repeat: %lld ms", delta))
                                } else if entry.reused {
                                    Text(reviewLabel("Timing unavailable"))
                                }
                            }.font(.caption)
                        }
                    }
                }
            } else if busy {
                ProgressView().controlSize(.small)
            }
        }
        .disabled(busy)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { load() }
        .onChange(of: task) { _, _ in load() }
        .onChange(of: activity) { _, state in if state != .key { started = nil } }
        .onChange(of: canMeasure) { _, _ in load() }
        .onDisappear { generation = UUID(); started = nil; editing = false }
    }

    private func label(_ choice: TaskDecisionReview.Choice) -> String {
        reviewLabel(choice == .scope ? "Requirements first" : "Deadline first")
    }

    @ViewBuilder private func reminder(_ notice: TaskDecisionReview.Notice) -> some View {
        switch notice {
        case .waiting:
            Text(reviewLabel("One reminder if left unanswered, subject to notification settings."))
                .font(.caption).foregroundStyle(.secondary)
            Button(reviewLabel("Stop reminder")) { load(mute: true) }
                .accessibilityIdentifier("task-review-mute")
        case .muted:
            Text(reviewLabel("Reminder off")).font(.caption)
        case .scheduled:
            Text(reviewLabel("Reminder requested")).font(.caption)
        case .claimed, .failed:
            Text(reviewLabel("Reminder delivery unconfirmed")).font(.caption)
        }
    }

    private func save() {
        guard let selected else { return }
        // Exclude interrupted and long sessions instead of counting wall time as human effort.
        var elapsed: Int64?
        if let started, activity == .key, canMeasure,
           review?.choice == nil || review?.choice == selected {
            let interval = started.duration(to: .now)
            if interval > .zero && interval <= .seconds(300) {
                let parts = interval.components
                elapsed = max(1, parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
            }
        }
        load(saving: selected, elapsedMS: elapsed)
    }

    private func load(begin: Bool = false, saving: TaskDecisionReview.Choice? = nil,
                      elapsedMS: Int64? = nil, mute: Bool = false) {
        let operation = UUID()
        generation = operation
        busy = true
        failed = false
        let session = review
        if saving == nil && !mute { review = nil }
        editing = false
        started = nil
        Task {
            defer { if generation == operation { busy = false } }
            do {
                let result = try await viewModel.reviewTask(task, begin: begin, saving: saving,
                                                            session: session, elapsedMS: elapsedMS, mute: mute)
                guard generation == operation else { return }
                review = result
                selected = result.choice
                editing = begin
                if begin, activity == .key, canMeasure { started = .now }
            } catch {
                guard generation == operation else { return }
                failed = true
                review = nil
            }
        }
    }
}
