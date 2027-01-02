import Foundation
import SuisuiCore
import SwiftUI

/// Where a request to catch up lands when VoiceOver is listening.
enum TodayFocusTarget: Hashable {
    case upNext
    case deck
}

struct TodayDashboardView: View {
    let snapshot: TodayWorkflowSnapshot
    let schedule: ProjectBoardScheduleReadModel
    let deck: TodayDecisionDeck
    @ObservedObject var viewModel: TodayFeatureViewModel
    /// Handed to approval cards, which observe it themselves. Today only reads
    /// its own feature state.
    let board: ProjectBoardViewModel
    let displayName: String
    let dailyCapacityMinutes: Int
    let weatherState: TodayWeatherState
    let integrationsState: TodayIntegrationStates
    let selectTodayTask: (ProjectBoardTask) -> Void
    let openInspectorForTodayRailTask: (Int64) -> Void
    let playDailyPlanningReadout: () -> Void
    let openSchedule: () -> Void
    let skip: (TodayDecisionDeck.Card) -> Void
    let focusTarget: AccessibilityFocusState<TodayFocusTarget?>.Binding
    @Environment(\.suisuiComposeTask) private var composeTask
    @Environment(\.cockpitAuthoritativeContentWidth) private var authoritativeContentWidth

    private func makeDashboard(now: Date, calendar: Calendar, locale: Locale) -> TodayDashboardSnapshot {
        TodayDashboardSnapshotBuilder.make(
            today: snapshot,
            schedule: schedule,
            displayName: displayName,
            dailyCapacityMinutes: dailyCapacityMinutes,
            now: now,
            calendar: calendar,
            locale: locale,
            weatherState: weatherState,
            integrationsState: integrationsState
        )
    }

    var body: some View {
        let now = VisualEvidenceRuntimeContext.referenceDate()
        let calendar = VisualEvidenceRuntimeContext.runtimeCalendar()
        let dashboard = makeDashboard(now: now, calendar: calendar, locale: localizedDisplayLocale())
        let blocks = schedule.weeklyCockpit.days
            .filter { calendar.isDate($0.date, inSameDayAs: now) }
            .flatMap(\.blocks)
        let timedTaskIDs = TodayDayFlow(
            blocks: blocks,
            events: [],
            now: now,
            calendar: calendar
        ).taskIDs
        GeometryReader { proxy in
            let layoutWidth = CockpitSplitLayout.layoutWidth(
                measuredWidth: max(proxy.size.width, 1),
                authoritativeContentWidth: authoritativeContentWidth
            )
            // The window can report more than this column is offered, for
            // example beside the inspector; the smaller number is the real one.
            let isWide = CockpitLayoutPolicy.presentsSplitRail(
                contentWidth: Double(min(layoutWidth, proxy.size.width))
            )
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                    TodayDashboardHeaderView(
                        header: dashboard.header,
                        weather: dashboard.weather,
                        overdueCount: snapshot.plan.overdueCount
                    )
                    TodayBoardLayout(
                        isWide: isWide,
                        railWidth: CGFloat(CockpitLayoutPolicy.railWidth),
                        spacing: SuisuiSpacing.lg
                    ) {
                        lead
                        TodayDashboardRailView(
                            dashboard: dashboard,
                            blocks: blocks,
                            events: viewModel.externalEvents,
                            toggleCompletion: viewModel.toggleTaskCompletion,
                            openTask: openInspectorForTodayRailTask,
                            openSchedule: openSchedule
                        )
                        remainder(dashboard: dashboard, timedTaskIDs: timedTaskIDs)
                    }
                }
                .padding(.vertical, SuisuiSpacing.xl)
                .suisuiPageColumn(spansRail: isWide)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(isWide ? "today-wide-board" : "today-compact-board")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-briefing-panel")
        .accessibilityLabel("Today briefing")
    }

    /// The order of a visit: what to do now, then what needs an answer.
    private var lead: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            TodayNextActionCard(
                context: snapshot.assistantContext,
                tasks: snapshot.plan.tasks,
                recommendationChips: snapshot.recommendationChips,
                viewModel: viewModel,
                session: viewModel.focusSession,
                openInspector: openInspectorForTodayRailTask,
                captureTask: composeTask
            )
            .accessibilityFocused(focusTarget, equals: .upNext)
            TodayDecisionDeckView(deck: deck, viewModel: viewModel, board: board, skip: skip)
                .accessibilityFocused(focusTarget, equals: .deck)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func remainder(dashboard: TodayDashboardSnapshot, timedTaskIDs: Set<Int64>) -> some View {
        let nextUpTaskID = snapshot.assistantContext.task?.id
        return VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            TodayDashboardTaskListView(
                tasks: snapshot.plan.tasks.filter { task in
                    task.id != nextUpTaskID
                        && !timedTaskIDs.contains(task.id)
                        && !deck.taskIDs.contains(task.id)
                },
                selectedTaskID: viewModel.selectedTaskID,
                showsCompletedTasks: viewModel.showsCompletedWorkflowTasks,
                projectTitle: viewModel.projectTitle,
                setShowsCompletedTasks: viewModel.setShowsCompletedWorkflowTasks,
                toggleCompletion: viewModel.toggleTaskCompletion,
                selectTask: selectTodayTask
            )
            if !dashboard.externalActivity.rows.isEmpty {
                TodayExternalActivityCard(externalActivity: dashboard.externalActivity)
            }
            TodayPlanningSection(
                plan: snapshot.plan,
                dailyPlanningReview: viewModel.dailyPlanningReview ?? snapshot.dailyPlanningReviewPreview,
                viewModel: viewModel,
                playDailyPlanningReadout: playDailyPlanningReadout
            )
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
