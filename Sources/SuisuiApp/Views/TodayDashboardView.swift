import Foundation
import SuisuiCore
import SwiftUI

enum TodayDashboardLayoutMetrics {
    // Main needs room for task metadata and rail needs room for assistant actions.
    static let primaryMinimumWidth: CGFloat = 480
    static let railMinimumWidth = CGFloat(CockpitLayoutPolicy.railWidth)
    static let columnSpacing = CGFloat(CockpitLayoutPolicy.splitSpacing)
    static let sectionSpacing = SuisuiSpacing.lg
    static let widgetSpacing = SuisuiSpacing.md
    static let railWidgetMinHeight: CGFloat = 168
    static let horizontalInsets: CGFloat = 18
    // 900pt windows leave 864pt after the dashboard's horizontal insets.
    static let compactRailCardsMinimumWidth: CGFloat = 864
    static let twoColumnMinimumWidth = primaryMinimumWidth + railMinimumWidth + columnSpacing

    /// Prefer continuous rail only when the *laid-out* board width can host
    /// primary + rail. Authoritative window width alone can force split while
    /// GeometryReader still proposes a narrower detail column, which paints the
    /// rail over the task list.
    static func prefersContinuousRail(boardWidth: CGFloat) -> Bool {
        boardWidth + 0.5 >= twoColumnMinimumWidth
            && CockpitLayoutPolicy.presentsSplitRail(contentWidth: Double(boardWidth))
    }

    static func isWide(availableWidth: CGFloat) -> Bool {
        prefersContinuousRail(boardWidth: availableWidth)
    }
}

extension View {
    /// Today uses a denser dashboard card than other product surfaces. Keeping
    /// this treatment local avoids changing established cards elsewhere while
    /// preserving one shared border, inset, and elevation across the dashboard.
    func todayDashboardCard() -> some View {
        self.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(SuisuiSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(SuisuiSurface.groupedContent)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SuisuiBorder.subtle.opacity(0.72), lineWidth: 0.75)
            }
            .shadow(color: .black.opacity(0.045), radius: 5, y: 2)
    }
}

struct TodayDashboardView<CatchUpContent: View>: View {
    let snapshot: TodayWorkflowSnapshot
    let schedule: ProjectBoardScheduleReadModel
    let projectTitlesByTaskID: [Int64: String]
    @ObservedObject var viewModel: TodayFeatureViewModel
    @Binding var commandTitle: String
    let displayName: String
    let dailyCapacityMinutes: Int
    let weatherState: TodayWeatherState
    let integrationsState: TodayIntegrationStates
    let selectTodayTask: (ProjectBoardTask) -> Void
    let openInspectorForTodayRailTask: (Int64) -> Void
    let playDailyPlanningReadout: () -> Void
    /// When set, prefer this over GeometryReader width. NavigationSplitView can
    /// under-report the detail column during the first layout passes, which would
    /// otherwise keep the continuous rail stacked below the fold at 1024×676.
    let prefersContinuousRail: Bool?
    @ViewBuilder let catchUpContent: () -> CatchUpContent
    @FocusState private var isCaptureFocused: Bool
    @Environment(\.cockpitAuthoritativeContentWidth) private var authoritativeContentWidth

    private func makeDashboard(now: Date, calendar: Calendar, locale: Locale) -> TodayDashboardSnapshot {
        TodayDashboardSnapshotBuilder.make(
            today: snapshot,
            schedule: schedule,
            projectTitlesByTaskID: projectTitlesByTaskID,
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
        let dashboard = makeDashboard(
            now: VisualEvidenceRuntimeContext.referenceDate(),
            calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
            locale: localizedDisplayLocale()
        )
        GeometryReader { proxy in
            let proposedWidth = max(proxy.size.width, 1)
            // Authoritative AppKit width keeps 1024 evidence in split when the
            // GeometryReader under-measures, but never lay out wider than the
            // proposal — that is what stacked the rail on top of the task list.
            let layoutWidth = CockpitSplitLayout.layoutWidth(
                measuredWidth: proposedWidth,
                authoritativeContentWidth: authoritativeContentWidth
            )
            let boardWidth = min(layoutWidth, proposedWidth)
            let isWide = resolvedPrefersContinuousRail(boardWidth: boardWidth)
            let presentsCompactRailCardsHorizontally = !isWide
                && proposedWidth >= TodayDashboardLayoutMetrics.compactRailCardsMinimumWidth
            Group {
                if isWide {
                    // Keep the rail outside the primary ScrollView so vertical
                    // scrolling cannot let maxWidth: .infinity children clip it.
                    // Pin the HStack to the GeometryReader proposal so a wide
                    // ideal width cannot push the rail off the visible desk.
                    let railSpan = TodayDashboardLayoutMetrics.railMinimumWidth + 18
                    let primaryWidth = max(
                        boardWidth
                            - railSpan
                            - TodayDashboardLayoutMetrics.columnSpacing,
                        1
                    )
                    HStack(alignment: .top, spacing: TodayDashboardLayoutMetrics.columnSpacing) {
                        ScrollView(.vertical) {
                            mainContent(dashboard: dashboard)
                                .padding(.leading, 18)
                                .padding(.trailing, 8)
                                .padding(.vertical, 18)
                                .frame(width: max(primaryWidth - 8, 1), alignment: .topLeading)
                        }
                        .scrollIndicators(.never)
                        .frame(width: primaryWidth, alignment: .topLeading)
                        .clipped()

                        ScrollView(.vertical) {
                            TodayDashboardRailView(dashboard: dashboard, presentsCardsHorizontally: false)
                                .padding(.trailing, 18)
                                .padding(.vertical, 18)
                                .frame(
                                    width: TodayDashboardLayoutMetrics.railMinimumWidth,
                                    alignment: .topLeading
                                )
                        }
                        .scrollIndicators(.never)
                        .cockpitSplitSecondaryRail(width: railSpan)
                    }
                    .frame(
                        width: boardWidth,
                        height: proxy.size.height,
                        alignment: .topLeading
                    )
                    .clipped()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("today-wide-board")
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: TodayDashboardLayoutMetrics.sectionSpacing) {
                            mainContent(dashboard: dashboard)
                            TodayDashboardRailView(
                                dashboard: dashboard,
                                presentsCardsHorizontally: presentsCompactRailCardsHorizontally
                            )
                        }
                        .padding(TodayDashboardLayoutMetrics.horizontalInsets)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(width: boardWidth, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("today-compact-board")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("today-briefing-panel")
            .accessibilityLabel("Today briefing")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func resolvedPrefersContinuousRail(boardWidth: CGFloat) -> Bool {
        // Prefer continuous rail only when the laid-out board width clears the
        // two-column floor. Forcing split from a larger authoritative width
        // while GeometryReader proposes less paints the rail over the task list.
        if let prefersContinuousRail, prefersContinuousRail == false {
            return false
        }
        return TodayDashboardLayoutMetrics.prefersContinuousRail(boardWidth: boardWidth)
    }

    /// Top to bottom this is the order of a visit: what to do now, capture what
    /// just came up, clear what slipped, then the full list and the plan.
    private func mainContent(dashboard: TodayDashboardSnapshot) -> some View {
        VStack(alignment: .leading, spacing: TodayDashboardLayoutMetrics.sectionSpacing) {
            TodayDashboardHeaderView(
                header: dashboard.header,
                weather: dashboard.weather,
                overdueCount: snapshot.plan.overdueCount
            )
            TodayNextActionCard(
                context: snapshot.assistantContext,
                tasks: snapshot.plan.tasks,
                recommendationChips: snapshot.recommendationChips,
                viewModel: viewModel,
                session: viewModel.focusSession,
                openInspector: openInspectorForTodayRailTask,
                captureTask: { draft in
                    if let draft {
                        commandTitle = draft
                    }
                    isCaptureFocused = true
                }
            )
            TodayCaptureBar(
                commandTitle: $commandTitle,
                isFocused: $isCaptureFocused,
                viewModel: viewModel
            )
            catchUpContent()
            if !dashboard.externalActivity.rows.isEmpty {
                TodayExternalActivityCard(externalActivity: dashboard.externalActivity)
            }
            TodayDashboardTaskListView(
                tasks: snapshot.plan.tasks,
                rows: dashboard.tasks,
                selectedTaskID: viewModel.selectedTaskID,
                showsCompletedTasks: viewModel.showsCompletedWorkflowTasks,
                setShowsCompletedTasks: viewModel.setShowsCompletedWorkflowTasks,
                toggleCompletion: viewModel.toggleTaskCompletion,
                selectTask: selectTodayTask
            )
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
