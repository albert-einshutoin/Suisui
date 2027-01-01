import Foundation
import SuisuiCore
import SwiftUI
import UniformTypeIdentifiers

private enum DoneHistoryFilter: String, CaseIterable, Identifiable {
    case all
    case today
    case thisWeek
    case thisMonth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .today: "Today"
        case .thisWeek: "This Week"
        case .thisMonth: "This Month"
        }
    }
}

struct DoneWorkflowView: View {
    @ObservedObject var viewModel: ProjectBoardViewModel
    let appSettings: AppSettings
    @State private var historyFilter: DoneHistoryFilter = .all
    @AppStorage("projectBoard.done.insightsExpanded") private var insightsExpanded = false

    init(viewModel: ProjectBoardViewModel, appSettings: AppSettings = .default) {
        self.viewModel = viewModel
        self.appSettings = appSettings
    }

    private var analytics: DoneAnalyticsSummary {
        viewModel.derivedReadModels.doneAnalytics
    }

    private var filteredRecentTasks: [ProjectBoardTask] {
        let calendar = VisualEvidenceRuntimeContext.runtimeCalendar()
        let now = VisualEvidenceRuntimeContext.referenceDate()
        return analytics.recentTasks.filter { task in
            matchesHistoryFilter(task, now: now, calendar: calendar)
        }
    }

    private var historyGroups: [DoneHistoryGroup] {
        DoneHistoryGrouping.grouped(
            tasks: filteredRecentTasks,
            now: VisualEvidenceRuntimeContext.referenceDate(),
            calendar: VisualEvidenceRuntimeContext.runtimeCalendar()
        )
    }

    private var doneReceiptRows: [ExecutionReceiptHistoryRow] {
        Array(viewModel.executionReceiptHistorySnapshot.rows.prefix(4))
    }

    private func historySectionTitle(_ section: DoneHistorySection) -> LocalizedStringKey {
        switch section {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .lastSevenDays: "Last 7 days"
        case .older: "Older"
        }
    }

    var body: some View {
        CockpitPage {
            SuisuiScreenHeader(
                "Completed",
                subtitle: localizedCount(
                    analytics.completedTaskCount,
                    one: "%d task finished so far.",
                    other: "%d tasks finished so far."
                )
            )
            donePrimaryColumn
        } rail: {
            doneSummaryRail
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-workflow")
        .accessibilityLabel("Completed")
        .accessibilityHint("Reviews completed tasks, completed projects, and local recap.")
        .onAppear {
            // Load the same redacted audit snapshot Automation Activity uses so
            // the compact receipt strip is populated without opening the audit desk.
            viewModel.refreshExecutionReceiptAuditSnapshotsIfNeeded()
        }
    }

    @ViewBuilder private var donePrimaryColumn: some View {
        // A period to pick from means nothing before anything is finished.
        if !analytics.recentTasks.isEmpty {
            historyFilterBar
        }
        historyContent
    }

    @ViewBuilder private var doneSummaryRail: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            Text("Your Record")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            DoneStatRow(title: "Completed Tasks", value: "\(analytics.completedTaskCount)")
            DoneStatRow(title: "Completed Projects", value: "\(analytics.completedProjectCount)")
            if let onTimeRate = analytics.onTimeRate {
                DoneStatRow(title: "On-Time Rate", value: "\(Int(onTimeRate * 100))%")
            }
            DoneStatRow(
                title: "Streak",
                value: localizedCount(analytics.streakDays, one: "%d day", other: "%d days")
            )
        }
        .soloCard()
        DoneCompletionHeatmapView(buckets: analytics.completionHeatmapBuckets)
        // An empty receipt card says nothing about finished work, so the
        // panel appears only once there is evidence or a failure to report.
        if showsExecutionReceipts {
            doneExecutionReceiptsPanel
        }
        doneInsights
    }

    private var historyFilterBar: some View {
        SuisuiChoiceBar(
            choices: DoneHistoryFilter.allCases.map {
                .init(
                    value: $0,
                    title: localizedDisplay($0.title),
                    identifier: "done-history-filter-\($0.rawValue)"
                )
            },
            selection: $historyFilter
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-history-filters")
    }

    private var showsExecutionReceipts: Bool {
        viewModel.executionReceiptHistorySnapshot.unavailableMessage != nil || !doneReceiptRows.isEmpty
    }

    /// Habit analysis is for people who go looking for it. The counts and the
    /// heatmap already answer "how much did I finish", so this stays closed.
    private var doneInsights: some View {
        DisclosureGroup(isExpanded: $insightsExpanded) {
            VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
                DoneProductivityInsightView(
                    bestWeekdaySummary: analytics.bestWeekdaySummary,
                    bestHourSummary: analytics.bestHourSummary
                )
                DoneWeeklyTrendChartView(buckets: analytics.weeklyTrendBuckets)
                localRuleInsight
            }
            .padding(.top, SuisuiSpacing.md)
        } label: {
            Text("Insights")
                .font(SuisuiTypography.sectionTitle)
        }
        .soloCard()
        .accessibilityIdentifier("done-insights")
    }

    private var localRuleInsight: some View {
        Label {
            Text(LocalizedStringKey(analytics.localRuleInsight))
        } icon: {
            Image(systemName: "lock.doc")
        }
        .font(SuisuiTypography.metadata)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("done-local-rule-insight")
    }

    private var doneExecutionReceiptsPanel: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("Execution Receipts")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            if let unavailableMessage = viewModel.executionReceiptHistorySnapshot.unavailableMessage {
                Text(unavailableMessage)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(doneReceiptRows) { row in
                    ExecutionReceiptHistoryRowView(row: row)
                }
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-execution-receipts")
    }

    @ViewBuilder private var historyContent: some View {
        if filteredRecentTasks.isEmpty, !analytics.recentTasks.isEmpty {
            ContentUnavailableView(
                "Nothing completed in this period",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Choose All to see earlier work.")
            )
            .soloCard()
        } else if filteredRecentTasks.isEmpty {
            ContentUnavailableView(
                "No completed tasks yet",
                systemImage: "checkmark.circle",
                description: Text("Tasks appear here after they are completed.")
            )
            .soloCard()
        } else {
            ForEach(historyGroups, id: \.section) { group in
                VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                    Text(historySectionTitle(group.section))
                        .font(SuisuiTypography.sectionTitle)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.tasks) { task in
                        DoneTaskHistoryRow(task: task, viewModel: viewModel)
                        if task.id != group.tasks.last?.id {
                            Divider()
                        }
                    }
                }
                .soloCard()
            }
        }
    }

    private func matchesHistoryFilter(
        _ task: ProjectBoardTask,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        guard historyFilter != .all else {
            return true
        }
        guard let completedAt = task.completedAt.flatMap({
            SuisuiTimestampDisplay.parse($0, calendar: calendar)?.date
        }) else {
            return false
        }
        switch historyFilter {
        case .all:
            return true
        case .today:
            return calendar.isDate(completedAt, inSameDayAs: now)
        case .thisWeek:
            let startOfToday = calendar.startOfDay(for: now)
            let startOfWeek = calendar.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday
            return completedAt >= startOfWeek
        case .thisMonth:
            return calendar.isDate(completedAt, equalTo: now, toGranularity: .month)
        }
    }
}

struct ExecutionUsageMeterSummaryView: View {
    let snapshot: ExecutionUsageMeterSnapshot
    let managedAIBilling: ManagedAIBillingSettings

    private var usageThresholdRows: [ManagedAIUsageThresholdRow] {
        managedAIBilling.usageThresholdRows(for: snapshot)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            if let unavailableMessage = snapshot.unavailableMessage {
                ContentUnavailableView(
                    "Execution usage meter is unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(unavailableMessage)
                )
            } else {
                Text("AI Usage Meter")
                    .font(SuisuiTypography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                DoneStatRow(title: "Total Tokens", value: snapshot.summary.totalTokenLabel)
                DoneStatRow(title: "AI Runs", value: snapshot.summary.receiptCountLabel)
                DoneStatRow(title: "Cost", value: snapshot.summary.costLabel)

                if let latestDay = snapshot.dailyRows.first {
                    ExecutionUsageMeterBucketRowView(title: "Latest Day", row: latestDay)
                }
                if let latestMonth = snapshot.monthlyRows.first {
                    ExecutionUsageMeterBucketRowView(title: "Latest Month", row: latestMonth)
                }
                if let topProject = snapshot.projectRows.first {
                    ExecutionUsageMeterBucketRowView(title: "Top Project", row: topProject)
                }
                if !usageThresholdRows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Usage Threshold Status")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(usageThresholdRows) { row in
                            ManagedAIUsageThresholdRowView(row: row)
                        }
                    }
                    .accessibilityIdentifier("ai-usage-threshold-status")
                }
                Text(snapshot.scopeLabel)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ai-usage-meter-scope")
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI Usage Meter")
        .accessibilityValue(snapshot.accessibilityValue)
        .accessibilityHint("Shows receipt-derived token and cost usage without raw prompts, receipt identifiers, or provider secrets.")
    }
}

private struct ManagedAIUsageThresholdRowView: View {
    let row: ManagedAIUsageThresholdRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
                Text(row.title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: SuisuiSpacing.sm)
                Label(row.statusLabel, systemImage: statusSystemImage)
                    .foregroundStyle(row.status == .exceeded ? SuisuiTone.danger.color : SuisuiTone.positive.color)
            }
            Text(verbatim: "\(row.usedLabel) / \(row.capLabel)")
        }
        .font(SuisuiTypography.metadata.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
        .accessibilityValue(row.accessibilityValue)
        .accessibilityIdentifier("ai-usage-threshold-row-\(row.scope.rawValue)")
    }

    private var statusSystemImage: String {
        row.status == .exceeded ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
    }
}

private struct ExecutionUsageMeterBucketRowView: View {
    let title: LocalizedStringKey
    let row: ExecutionUsageMeterBucketRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: SuisuiSpacing.sm)
                Text(row.title)
                    .lineLimit(1)
            }
            Text(verbatim: "\(row.summary.totalTokenLabel) · \(row.summary.costLabel)")
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .font(SuisuiTypography.metadata.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(row.accessibilityValue)
    }
}

struct ExecutionReceiptHistoryFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var writableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct DoneStatRow: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
            Text(title)
                .font(SuisuiTypography.metadata)
                .foregroundStyle(.secondary)
            Spacer(minLength: SuisuiSpacing.sm)
            Text(value)
                .font(SuisuiTypography.cardTitle)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

private struct DoneWeeklyTrendChartView: View {
    let buckets: [DoneAnalyticsWeekBucket]

    private var maxCount: Int {
        max(buckets.map(\.completedCount).max() ?? 1, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Monthly Trend")
                .font(.body.weight(.semibold))

            if buckets.isEmpty {
                Text("Not enough data yet.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100, alignment: .center)
            } else {
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(buckets, id: \.weekLabel) { bucket in
                        VStack(spacing: 6) {
                            Text("\(bucket.completedCount)")
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                            RoundedRectangle(cornerRadius: SuisuiRadius.control)
                                .fill(SuisuiBrand.soloBlue)
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: 8,
                                    maxHeight: max(8, CGFloat(bucket.completedCount) / CGFloat(maxCount) * 80)
                                )
                            Text(bucket.weekLabel)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(bucket.weekLabel)
                        .accessibilityValue(localizedTaskCount(bucket.completedCount))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-weekly-trend")
    }
}

private struct DoneCompletionHeatmapView: View {
    let buckets: [DoneAnalyticsDayBucket]
    private static let cellSize: CGFloat = 26
    private let columns = [
        GridItem(.adaptive(minimum: Self.cellSize, maximum: Self.cellSize), spacing: 6)
    ]

    private var maxCompletedCount: Int {
        max(buckets.map(\.completedCount).max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            Text("Last 28 days")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(buckets, id: \.dayKey) { bucket in
                    heatmapCell(count: bucket.completedCount)
                        .accessibilityElement()
                        .accessibilityIdentifier("done-heatmap-day-\(bucket.dayKey)")
                        .accessibilityLabel(String(format: String(localized: "Completed tasks on %@"), bucket.dayKey))
                        .accessibilityValue(localizedTaskCount(bucket.completedCount))
                }
            }

            HStack(spacing: 6) {
                Text("Fewer completions")
                heatmapCell(count: 0)
                heatmapCell(count: max(maxCompletedCount / 2, 1))
                heatmapCell(count: maxCompletedCount)
                Text("More completions")
            }
            .font(SuisuiTypography.compactLabel)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("done-heatmap-legend")
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-completion-heatmap")
    }

    private func heatmapColor(for count: Int) -> Color {
        guard count > 0 else {
            return Color.secondary.opacity(0.10)
        }
        let normalized = min(Double(count) / Double(maxCompletedCount), 1.0)
        return SuisuiTone.positive.color.opacity(0.25 + normalized * 0.55)
    }

    private func heatmapMarkerDiameter(for count: Int) -> CGFloat {
        guard count > 0 else {
            return 0
        }
        let normalized = min(Double(count) / Double(maxCompletedCount), 1.0)
        return 3 + CGFloat(normalized * 6)
    }

    /// The dot grows with the count, so the amount never depends on colour alone.
    private func heatmapCell(count: Int) -> some View {
        RoundedRectangle(cornerRadius: SuisuiSpacing.sm, style: .continuous)
            .fill(heatmapColor(for: count))
            .frame(width: Self.cellSize, height: Self.cellSize)
            .overlay {
                if count > 0 {
                    Circle()
                        .foregroundStyle(.primary.opacity(0.55))
                        .frame(
                            width: heatmapMarkerDiameter(for: count),
                            height: heatmapMarkerDiameter(for: count)
                        )
                }
            }
    }
}

private struct DoneProductivityInsightView: View {
    let bestWeekdaySummary: DoneAnalyticsBestWeekdaySummary
    let bestHourSummary: DoneAnalyticsBestHourSummary
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    private let columns = [
        GridItem(.adaptive(minimum: 180), spacing: 10, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            DoneInsightTile(
                title: "Best Day",
                value: bestWeekdayValue,
                detail: bestWeekdayDetail,
                systemImage: "calendar.badge.clock"
            )
            .accessibilityIdentifier("done-best-weekday-summary")

            DoneInsightTile(
                title: "Peak Time",
                value: bestHourValue,
                detail: bestHourDetail,
                systemImage: "clock.badge.checkmark"
            )
            .accessibilityIdentifier("done-best-hour-summary")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("done-productivity-insight")
    }

    private var bestWeekdayValue: String {
        guard let weekday = bestWeekdaySummary.weekday else {
            return String(localized: "No completion history yet")
        }
        return Self.weekdayLabel(for: weekday, calendar: calendar, locale: locale, timeZone: timeZone)
    }

    private var bestWeekdayDetail: String {
        guard !bestWeekdaySummary.isEmpty else {
            return String(localized: "Complete tasks to build weekday trends.")
        }
        return localizedCount(
            bestWeekdaySummary.completedCount,
            one: "%d task completed on this weekday.",
            other: "%d tasks completed on this weekday."
        )
    }

    private var bestHourValue: String {
        guard let hour = bestHourSummary.hour else {
            return String(localized: "No peak time yet")
        }
        return Self.hourLabel(for: hour)
    }

    private var bestHourDetail: String {
        guard !bestHourSummary.isEmpty else {
            return String(localized: "Completed tasks with timestamps will show hourly trends.")
        }
        return localizedDisplay(
            "%@ around %@, usually %@.",
            localizedCount(
                bestHourSummary.completedCount,
                one: "%d task",
                other: "%d tasks"
            ),
            bestHourValue,
            localizedTimeOfDayLabel
        )
    }

    private var localizedTimeOfDayLabel: String {
        switch bestHourSummary.timeOfDay {
        case .morning:
            return String(localized: "Morning")
        case .afternoon:
            return String(localized: "Afternoon")
        case .evening:
            return String(localized: "Evening")
        case .night:
            return String(localized: "Night")
        case nil:
            return String(localized: "No peak time yet")
        }
    }

    private static func weekdayLabel(
        for weekday: Int,
        calendar: Calendar,
        locale: Locale,
        timeZone: TimeZone
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = timeZone
        let labels = formatter.weekdaySymbols ?? []
        let labelIndex = weekday - 1
        return labels.indices.contains(labelIndex) ? labels[labelIndex] : String(localized: "Weekday")
    }

    private static func hourLabel(for hour: Int) -> String {
        String(format: "%02d:00", hour)
    }
}

private struct DoneInsightTile: View {
    let title: LocalizedStringKey
    let value: String
    let detail: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.body)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DoneTaskHistoryRow: View {
    let task: ProjectBoardTask
    @ObservedObject var viewModel: ProjectBoardViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: task.status == .done ? "checkmark.circle.fill" : "arrow.uturn.backward.circle")
                .foregroundStyle(task.status == .done ? SuisuiTone.positive.color : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(SuisuiTypography.body.weight(.medium))
                    .lineLimit(2)
                Text(doneMetadata)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            DoneTaskHistoryActions(task: task, viewModel: viewModel)
        }
    }

    private var doneMetadata: String {
        let projectTitle = viewModel.projectTitle(for: task)
        if let completedAt = task.completedAt {
            // `completedAt` is a stored ISO8601 instant. Printing it verbatim
            // showed the user "2026-07-09T12:00:00Z" — a UTC machine string on
            // the one screen that exists to celebrate finished work.
            return localizedDisplay(
                "%@ completed at %@",
                projectTitle,
                SuisuiTimestampDisplay.absolute(
                    completedAt,
                    calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
                    locale: localizedDisplayLocale()
                )
            )
        }
        return localizedDisplay("%@ completed", projectTitle)
    }
}

private struct DoneTaskHistoryActions: View {
    let task: ProjectBoardTask
    @ObservedObject var viewModel: ProjectBoardViewModel

    var body: some View {
        Menu {
            Button {
                viewModel.enqueueDoneFollowUpDraft(for: task.id)
            } label: {
                Label("Follow Up", systemImage: "plus.bubble")
            }
            .accessibilityIdentifier("done-follow-up-task-\(task.id)")
            .accessibilityHint("Creates a Pending Actions item; no tasks are created until approval.")

            if task.status == .done {
                Button {
                    viewModel.reopenCompletedTask(id: task.id)
                } label: {
                    Label("Put Back on the List", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("done-reopen-task-\(task.id)")
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuIndicator(.hidden)
        .buttonStyle(.suisuiSecondary)
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel(localizedDisplay("Actions for %@", task.title))
        .accessibilityIdentifier("done-history-row-actions-\(task.id)")
    }
}

struct ExecutionReceiptHistoryRowView: View {
    let row: ExecutionReceiptHistoryRow
    /// The tool name, usage, sources and digest matter when auditing a run, so
    /// only Automation Activity prints them, and only when asked. Elsewhere a row says what happened.
    var showsAuditDetail = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
            Image(systemName: statusSystemImage)
                .foregroundStyle(statusTint)
            VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                Text(row.outcomeSummary)
                    .font(SuisuiTypography.body.weight(.medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(row.statusLabel) · \(occurredAtLabel)")
                    .font(SuisuiTypography.metadata.monospacedDigit())
                    .foregroundStyle(.secondary)
                if showsAuditDetail {
                    Text(verbatim: [row.toolLabel, row.usageLabel, row.referenceSummary, row.sourceSummary]
                        .joined(separator: " · "))
                        .font(SuisuiTypography.metadata)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.receiptIDLabel)
                        .font(SuisuiTypography.metadata.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("execution-receipt-row-\(row.id)")
        .onAppear { AppRuntimeFactory.recordPublicAlphaResultDisplayed(receiptID: row.id) }
        .accessibilityLabel("Execution receipt")
        .accessibilityValue(row.accessibilityValue)
        .accessibilityHint("Shows the redacted outcome, usage state, references, sources, and receipt identifier for approved AI work.")
    }

    private var occurredAtLabel: String {
        SuisuiTimestampDisplay.absolute(
            row.occurredAt,
            includesTime: true,
            calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
            locale: localizedDisplayLocale()
        )
    }

    private var statusSystemImage: String {
        switch row.status {
        case .notStarted:
            return "circle"
        case .running:
            return "arrow.triangle.2.circlepath"
        case .succeeded:
            return "checkmark.circle.fill"
        case .failed:
            return "xmark.octagon.fill"
        case .skipped:
            return "forward.end.circle"
        case .canceled:
            return "stop.circle"
        }
    }

    private var statusTint: Color {
        switch row.status {
        case .notStarted, .skipped, .canceled:
            return .secondary
        case .running:
            return SuisuiBrand.soloBlue
        case .succeeded:
            return SuisuiTone.positive.color
        case .failed:
            return SuisuiTone.danger.color
        }
    }
}
