import Foundation
import SuisuiCore
import SwiftUI
import UniformTypeIdentifiers

struct TodayWorkflowView: View {
    @StateObject private var viewModel: TodayFeatureViewModel
    @StateObject private var weatherModel: TodayWeatherModel
    var selectTodayTask: (ProjectBoardTask) -> Void = { _ in }
    var openInspectorForTodayRailTask: (Int64) -> Void = { _ in }
    var playDailyPlanningReadout: () -> Void = {}
    let dashboardDisplayName: String
    let dashboardDailyCapacityMinutes: Int
    let dashboardWeatherState: TodayWeatherState?
    let initiallyExpandsCatchUp: Bool
    var catchUpFocusRevision: Int? = nil
    var onCatchUpFocusConsumed: (Int) -> Bool = { _ in true }
    /// Board window width drives the continuous rail at 1024×676; GeometryReader
    /// alone can under-measure the NavigationSplitView detail column.
    var prefersContinuousRail: Bool? = nil
    @State private var commandTitle = ""
    @State private var isCatchUpExpanded = false
    @AccessibilityFocusState private var isCatchUpFocused: Bool

    init(
        viewModel: ProjectBoardViewModel,
        selectTodayTask: @escaping (ProjectBoardTask) -> Void = { _ in },
        openInspectorForTodayRailTask: @escaping (Int64) -> Void = { _ in },
        playDailyPlanningReadout: @escaping () -> Void = {},
        dashboardDisplayName: String = "",
        dashboardDailyCapacityMinutes: Int = AppSettings.default.dailyWorkCapacityMinutes,
        dashboardWeatherState: TodayWeatherState? = nil,
        weatherModel: TodayWeatherModel? = nil,
        initiallyExpandsCatchUp: Bool = false,
        catchUpFocusRevision: Int? = nil,
        onCatchUpFocusConsumed: @escaping (Int) -> Bool = { _ in true },
        prefersContinuousRail: Bool? = nil
    ) {
        _viewModel = StateObject(wrappedValue: TodayFeatureViewModel(board: viewModel))
        _weatherModel = StateObject(wrappedValue: weatherModel ?? AppRuntimeFactory.makeTodayWeatherModel())
        self.selectTodayTask = selectTodayTask
        self.openInspectorForTodayRailTask = openInspectorForTodayRailTask
        self.playDailyPlanningReadout = playDailyPlanningReadout
        self.dashboardDisplayName = dashboardDisplayName
        self.dashboardDailyCapacityMinutes = dashboardDailyCapacityMinutes
        self.dashboardWeatherState = dashboardWeatherState
        self.initiallyExpandsCatchUp = initiallyExpandsCatchUp
        self.catchUpFocusRevision = catchUpFocusRevision
        self.onCatchUpFocusConsumed = onCatchUpFocusConsumed
        self.prefersContinuousRail = prefersContinuousRail
        _isCatchUpExpanded = State(initialValue: initiallyExpandsCatchUp)
    }

    var body: some View {
        let snapshot = viewModel.snapshot
        TodayDashboardView(
            snapshot: snapshot,
            schedule: viewModel.schedule,
            projectTitlesByTaskID: viewModel.projectTitlesByTaskID,
            viewModel: viewModel,
            commandTitle: $commandTitle,
            displayName: dashboardDisplayName,
            dailyCapacityMinutes: dashboardDailyCapacityMinutes,
            weatherState: resolvedWeatherState,
            integrationsState: resolvedIntegrationsState,
            selectTodayTask: selectTodayTask,
            openInspectorForTodayRailTask: openInspectorForTodayRailTask,
            playDailyPlanningReadout: playDailyPlanningReadout,
            prefersContinuousRail: prefersContinuousRail
        ) {
            catchUpSection
        }
        .task {
            await weatherModel.refreshIfNeeded()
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

    private var catchUpSection: some View {
        Group {
            if viewModel.catchUpCount > 0 {
                DisclosureGroup(isExpanded: $isCatchUpExpanded) {
                    CatchUpWorkflowView(viewModel: viewModel)
                        .frame(minHeight: 360)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: String(localized: "Catch Up (%d)"), viewModel.catchUpCount))
                            Text("Review overdue work, then complete, reschedule, or defer one item.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "clock.badge.exclamationmark")
                    }
                }
                .accessibilityIdentifier("today-catch-up-section")
                .accessibilityHint("Expands overdue and missed work actions without leaving Today.")
                .accessibilityFocused($isCatchUpFocused)
                .todayDashboardCard()
            }
        }
        .onAppear {
            if initiallyExpandsCatchUp,
               viewModel.catchUpCount > 0 {
                DispatchQueue.main.async {
                    isCatchUpFocused = true
                }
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
            isCatchUpExpanded = true
            DispatchQueue.main.async {
                isCatchUpFocused = true
            }
        }
        .onChange(of: viewModel.catchUpCount) { _, _ in
            // Restoration can publish its one-shot focus before the first
            // derived read-model load finishes. Retrying on count publication
            // keeps the intent pending without showing an empty section.
            applyCatchUpFocusIfNeeded(catchUpFocusRevision)
        }
    }

    private func applyCatchUpFocusIfNeeded(_ revision: Int?) {
        guard let revision,
              viewModel.catchUpCount > 0 else {
            return
        }
        isCatchUpExpanded = true
        // SwiftUI needs one layout pass to publish the expanded AX subtree.
        // Moving AX focus then also scrolls the containing workflow surface to
        // the disclosure without adding persistent layout state.
        DispatchQueue.main.async {
            guard onCatchUpFocusConsumed(revision) else {
                return
            }
            isCatchUpFocused = true
        }
    }

}

private struct TodayDailyPlanningReviewPanel: View {
    @ObservedObject var viewModel: TodayFeatureViewModel
    let review: DailyPlanningReview?
    let playDailyPlanningReadout: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Label("Daily Planning Review", systemImage: "sparkles")
                    .font(SuisuiTypography.sectionTitle)
                Spacer(minLength: 8)
                Text("Suggestion only")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(SuisuiSurface.groupedContent, in: Capsule())
            }

            if let review {
                if !review.focusItems.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(review.focusItems.prefix(3)) { item in
                            HStack(spacing: 7) {
                                Image(systemName: "target")
                                    .font(.caption)
                                    .foregroundStyle(SuisuiBrand.soloBlue)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Text(LocalizedStringKey(item.reason))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                            }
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
                .controlSize(.small)
                .help("Read the review or prepare a reviewable task draft.")
                .accessibilityIdentifier("today-daily-planning-actions-menu")
                .accessibilityLabel("Daily planning review actions")
                .accessibilityHint("Opens read aloud and draft actions without changing tasks, Calendar, or Reminders.")
            } else {
                Text("Preparing Daily Planning Review…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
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
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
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
                        Label("Schedule Draft", systemImage: "calendar.badge.clock")
                    }
                    .disabled(plan.timeBlocks.isEmpty)
                    .accessibilityIdentifier("today-schedule-draft-button")
                    .accessibilityHint("Creates a local schedule draft without writing Calendar.")
                    if let draft = viewModel.scheduleDraft {
                        Text(localizedCount(draft.timeBlocks.count, one: "%d block ready", other: "%d blocks ready"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("today-schedule-draft-status")
                    }
                }
            }
            .padding(.top, SuisuiSpacing.md)
        } label: {
            Label("Plan the Day", systemImage: "calendar.day.timeline.left")
                .font(SuisuiTypography.sectionTitle)
        }
        .todayDashboardCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-planning-section")
    }
}

private struct TodayTimeBlockList: View {
    let plan: TodayWorkflowPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time Blocks")
                .font(.subheadline.weight(.semibold))

            if plan.timeBlocks.isEmpty {
                Text("No scheduled blocks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(plan.timeBlocks) { block in
                    HStack(spacing: 8) {
                        Text(block.label)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 84, alignment: .leading)
                        Text(block.task.title)
                            .font(.caption.weight(.medium))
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
