import Foundation
import SuisuiCore
import SwiftUI
import UniformTypeIdentifiers

struct TodayWorkflowView: View {
    @StateObject private var viewModel: TodayFeatureViewModel
    @StateObject private var weatherModel: TodayWeatherModel
    /// Not observed here: everything this screen draws arrives through the
    /// feature state, so unrelated board changes do not redraw Today.
    private let board: ProjectBoardViewModel
    var selectTodayTask: (ProjectBoardTask) -> Void = { _ in }
    var openInspectorForTodayRailTask: (Int64) -> Void = { _ in }
    var openSchedule: () -> Void = {}
    var playDailyPlanningReadout: () -> Void = {}
    let dashboardDisplayName: String
    let dashboardDailyCapacityMinutes: Int
    let dashboardWeatherState: TodayWeatherState?
    let initiallyExpandsCatchUp: Bool
    var catchUpFocusRevision: Int? = nil
    var onCatchUpFocusConsumed: (Int) -> Bool = { _ in true }
    /// Questions put off during this visit, oldest first.
    @State private var skippedCards: [String] = []
    /// Someone asked for their missed work by name, so it leads the deck.
    @State private var leadsWithMissedWork = false
    @AccessibilityFocusState private var focusTarget: TodayFocusTarget?

    init(
        viewModel: ProjectBoardViewModel,
        selectTodayTask: @escaping (ProjectBoardTask) -> Void = { _ in },
        openInspectorForTodayRailTask: @escaping (Int64) -> Void = { _ in },
        openSchedule: @escaping () -> Void = {},
        playDailyPlanningReadout: @escaping () -> Void = {},
        dashboardDisplayName: String = "",
        dashboardDailyCapacityMinutes: Int = AppSettings.default.dailyWorkCapacityMinutes,
        dashboardWeatherState: TodayWeatherState? = nil,
        weatherModel: TodayWeatherModel? = nil,
        initiallyExpandsCatchUp: Bool = false,
        catchUpFocusRevision: Int? = nil,
        onCatchUpFocusConsumed: @escaping (Int) -> Bool = { _ in true }
    ) {
        _viewModel = StateObject(wrappedValue: TodayFeatureViewModel(board: viewModel))
        _weatherModel = StateObject(wrappedValue: weatherModel ?? AppRuntimeFactory.makeTodayWeatherModel())
        board = viewModel
        self.openSchedule = openSchedule
        self.selectTodayTask = selectTodayTask
        self.openInspectorForTodayRailTask = openInspectorForTodayRailTask
        self.playDailyPlanningReadout = playDailyPlanningReadout
        self.dashboardDisplayName = dashboardDisplayName
        self.dashboardDailyCapacityMinutes = dashboardDailyCapacityMinutes
        self.dashboardWeatherState = dashboardWeatherState
        self.initiallyExpandsCatchUp = initiallyExpandsCatchUp
        self.catchUpFocusRevision = catchUpFocusRevision
        self.onCatchUpFocusConsumed = onCatchUpFocusConsumed
        _leadsWithMissedWork = State(initialValue: initiallyExpandsCatchUp)
    }

    var body: some View {
        let snapshot = viewModel.snapshot
        TodayDashboardView(
            snapshot: snapshot,
            schedule: viewModel.schedule,
            deck: deck,
            viewModel: viewModel,
            board: board,
            displayName: dashboardDisplayName,
            dailyCapacityMinutes: dashboardDailyCapacityMinutes,
            weatherState: resolvedWeatherState,
            integrationsState: resolvedIntegrationsState,
            selectTodayTask: selectTodayTask,
            openInspectorForTodayRailTask: openInspectorForTodayRailTask,
            playDailyPlanningReadout: playDailyPlanningReadout,
            openSchedule: openSchedule,
            skip: skip,
            focusTarget: $focusTarget
        )
        .task {
            await weatherModel.refreshIfNeeded()
        }
        .onAppear {
            loadToday()
            if initiallyExpandsCatchUp,
               viewModel.catchUpCount > 0 {
                focusCatchUp()
            }
            applyCatchUpFocusIfNeeded(catchUpFocusRevision)
        }
        .onChange(of: catchUpFocusRevision) { _, revision in
            applyCatchUpFocusIfNeeded(revision)
        }
        .onChange(of: initiallyExpandsCatchUp) { _, shouldExpand in
            guard shouldExpand,
                  viewModel.catchUpCount > 0 else {
                return
            }
            leadsWithMissedWork = true
            focusCatchUp()
        }
        .onChange(of: viewModel.catchUpCount) { _, _ in
            // Restoration can publish its one-shot focus before the first
            // derived read-model load finishes. Retrying on count publication
            // keeps the intent pending without moving focus to nothing.
            applyCatchUpFocusIfNeeded(catchUpFocusRevision)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-workflow")
        .accessibilityLabel("Today")
    }

    /// Evidence pins a sample-like weather chip without calling WeatherKit.
    private var resolvedWeatherState: TodayWeatherState {
        if let dashboardWeatherState {
            return dashboardWeatherState
        }
        // Capture sets the reference instant even when the full locale triplet
        // is still resolving; weather density must not wait on WeatherKit.
        if ProcessInfo.processInfo.environment["SUISUI_VISUAL_EVIDENCE_REFERENCE_INSTANT"] != nil {
            return .available(
                temperatureCelsius: 23,
                location: "Shibuya",
                updatedAt: VisualEvidenceRuntimeContext.referenceDate()
            )
        }
        return weatherModel.state
    }

    /// Evidence fills External Changes with sanitized synced rows (counts only),
    /// never Calendar “synced” chrome on the Schedule desk.
    private var resolvedIntegrationsState: TodayIntegrationStates {
        guard ProcessInfo.processInfo.environment["SUISUI_VISUAL_EVIDENCE_REFERENCE_INSTANT"] != nil else {
            return viewModel.integrationStates
        }
        let reference = VisualEvidenceRuntimeContext.referenceDate()
        return TodayIntegrationStates(
            calendar: .synced(lastSyncedAt: reference, itemCount: 3),
            slack: .synced(
                lastSyncedAt: reference.addingTimeInterval(-3_600),
                itemCount: 2
            )
        )
    }

    private var deck: TodayDecisionDeck {
        TodayDecisionDeck(
            approvals: viewModel.waitingApprovals,
            missed: viewModel.missedTaskReview.immediateQueue,
            inbox: viewModel.unsortedInbox,
            nextUpTaskID: viewModel.snapshot.assistantContext.task?.id,
            skipped: skippedCards,
            leadsWithMissedWork: leadsWithMissedWork
        )
    }

    private func skip(_ card: TodayDecisionDeck.Card) {
        leadsWithMissedWork = false
        skippedCards.removeAll { $0 == card.id }
        skippedCards.append(card.id)
    }

    /// The calendar screen shares this schedule and can leave it on another week.
    private func loadToday() {
        let now = VisualEvidenceRuntimeContext.referenceDate()
        let calendar = VisualEvidenceRuntimeContext.runtimeCalendar()
        if !viewModel.schedule.weeklyCockpit.days.contains(where: { calendar.isDate($0.date, inSameDayAs: now) }) {
            viewModel.showScheduleForToday(now, calendar: calendar)
        }
        board.refreshExternalScheduleEvents(around: now, calendar: calendar)
    }

    private func applyCatchUpFocusIfNeeded(_ revision: Int?) {
        guard let revision,
              viewModel.catchUpCount > 0 else {
            return
        }
        leadsWithMissedWork = true
        // SwiftUI needs one layout pass to publish the reordered deck. Moving
        // AX focus then also scrolls Today to it without persistent state.
        DispatchQueue.main.async {
            guard onCatchUpFocusConsumed(revision) else {
                return
            }
            focusTarget = catchUpTarget
        }
    }

    private func focusCatchUp() {
        DispatchQueue.main.async {
            focusTarget = catchUpTarget
        }
    }

    /// The only missed task can already be the one thing to do now, and then the
    /// deck has nothing to ask about it.
    private var catchUpTarget: TodayFocusTarget {
        deck.containsMissedWork ? .deck : .upNext
    }
}

private struct TodayDailyPlanningReviewPanel: View {
    @ObservedObject var viewModel: TodayFeatureViewModel
    let review: DailyPlanningReview?
    let playDailyPlanningReadout: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Daily Planning Review")
                    .font(.body.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Suggestion only")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let review {
                if !review.focusItems.isEmpty {
                    VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                        ForEach(review.focusItems.prefix(3)) { item in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                Text(LocalizedStringKey(item.reason))
                                    .foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("today-daily-planning-focus-\(item.taskID)")
                        }
                    }
                }

                Menu {
                    Button {
                        playDailyPlanningReadout()
                    } label: {
                        Label("Read Aloud", systemImage: "speaker.wave.2")
                    }
                    .accessibilityIdentifier("today-daily-planning-readout")
                    .accessibilityHint("Uses local TTS to read the review without changing tasks or writing Calendar.")

                    Button {
                        viewModel.enqueueDailyPlanningActionDraft(kind: .startRecommended)
                    } label: {
                        Label("Draft Start", systemImage: "play.circle")
                    }
                    .disabled(review.recommendedTaskID == nil)
                    .accessibilityIdentifier("today-daily-planning-draft-start")
                    .accessibilityHint("Creates a Pending Actions item for approval without changing the task.")

                    Button {
                        viewModel.enqueueDailyPlanningActionDraft(kind: .deferRecommendedToTomorrow)
                    } label: {
                        Label("Draft Defer", systemImage: "calendar.badge.clock")
                    }
                    .disabled(review.recommendedTaskID == nil)
                    .accessibilityIdentifier("today-daily-planning-draft-defer")
                    .accessibilityHint("Creates a Pending Actions item for approval without writing Calendar.")

                    Button {
                        viewModel.enqueueDailyPlanningActionDraft(kind: .moveRecommendedDueDateToToday)
                    } label: {
                        Label("Draft Move to Today", systemImage: "arrow.right.circle")
                    }
                    .disabled(review.recommendedTaskID == nil)
                    .accessibilityIdentifier("today-daily-planning-draft-move-today")
                    .accessibilityHint("Creates a Pending Actions item for approval; task due date and Calendar stay unchanged until approval.")

                    Button {
                        viewModel.enqueueDailyPlanningActionDraft(kind: .splitRecommendedTask)
                    } label: {
                        Label("Draft Split", systemImage: "square.split.2x1")
                    }
                    .disabled(review.recommendedTaskID == nil)
                    .accessibilityIdentifier("today-daily-planning-draft-split")
                    .accessibilityHint("Creates a Pending Actions item for approval; no tasks are created until approval.")
                } label: {
                    Label("Review actions…", systemImage: "ellipsis.circle")
                }
                .fixedSize()
                .help("Read the review or prepare a reviewable task draft.")
                .accessibilityIdentifier("today-daily-planning-actions-menu")
                .accessibilityLabel("Daily planning review actions")
                .accessibilityHint("Opens read aloud and draft actions without changing tasks, Calendar, or Reminders.")
            } else {
                Text("Preparing Daily Planning Review…")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloAssistantSignal()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-daily-planning-review")
        .accessibilityLabel("Daily Planning Review")
        .accessibilityHint("Shows a local proposal for today's focus without changing tasks or writing Calendar.")
    }
}

/// Everything that shapes the day rather than doing it. Collapsed by default:
/// the next action and the task list answer most visits without it.
struct TodayPlanningSection: View {
    let plan: TodayWorkflowPlan
    let dailyPlanningReview: DailyPlanningReview?
    @ObservedObject var viewModel: TodayFeatureViewModel
    let playDailyPlanningReadout: () -> Void
    @AppStorage("today.planning.expanded") private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: SuisuiSpacing.md) {
                    Text("Plan the Day")
                        .font(SuisuiTypography.sectionTitle)
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today-planning-toggle")
            .accessibilityValue(localizedDisplay(isExpanded ? "Expanded" : "Collapsed"))

            if isExpanded {
                TodayDailyPlanningReviewPanel(
                    viewModel: viewModel,
                    review: dailyPlanningReview,
                    playDailyPlanningReadout: playDailyPlanningReadout
                )
                TodayTimeBlockList(plan: plan)
                HStack(spacing: SuisuiSpacing.sm) {
                    Button {
                        _ = viewModel.prepareTodayScheduleDraft()
                    } label: {
                        Text("Schedule Draft")
                    }
                    .buttonStyle(.suisuiSecondary)
                    .disabled(plan.timeBlocks.isEmpty)
                    .accessibilityIdentifier("today-schedule-draft-button")
                    .accessibilityHint("Creates a local schedule draft without writing Calendar.")
                    if let draft = viewModel.scheduleDraft {
                        Text(localizedCount(draft.timeBlocks.count, one: "%d block ready", other: "%d blocks ready"))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("today-schedule-draft-status")
                    }
                }
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-planning-section")
    }
}

private struct TodayTimeBlockList: View {
    let plan: TodayWorkflowPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time Blocks")
                .font(.body.weight(.semibold))

            if plan.timeBlocks.isEmpty {
                Text("No scheduled blocks")
                    .font(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(plan.timeBlocks) { block in
                    HStack(spacing: 8) {
                        Text(block.label)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 84, alignment: .leading)
                        Text(block.task.title)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(block.task.title)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("today-time-block-row-\(block.id)")
                    .accessibilityLabel("\(block.label), \(block.task.title)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-time-block-list")
        .accessibilityLabel("Today time blocks")
        .accessibilityHint("Lists local focus blocks generated from due and overdue tasks.")
    }
}
