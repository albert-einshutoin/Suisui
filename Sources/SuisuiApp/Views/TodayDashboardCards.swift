import SuisuiCore
import SwiftUI

struct TodayDashboardWeeklyScheduleCard: View {
    let schedule: TodayWeeklyScheduleSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("This Week", systemImage: "calendar")
                .font(SuisuiTypography.sectionTitle)
            Text(localizedCount(schedule.scheduledTaskCount, one: "%d task scheduled", other: "%d tasks scheduled"))
                .font(.headline.monospacedDigit())
            Text(localizedCount(schedule.unscheduledTaskCount, one: "%d task needs scheduling", other: "%d tasks need scheduling"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if !schedule.rows.isEmpty {
                Divider()
                ForEach(schedule.rows) { row in
                    HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.dateLabel)
                                .font(.caption.weight(.semibold))
                            Text(row.timeLabel)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 86, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            if let durationMinutes = row.durationMinutes {
                                Text(localizedDurationMinutes(durationMinutes))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        [row.dateLabel, row.timeLabel, row.title]
                            .compactMap { $0.isEmpty ? nil : $0 }
                            .joined(separator: ". ")
                    )
                    .accessibilityValue(
                        row.durationMinutes.map(localizedDurationMinutes) ?? ""
                    )
                    .accessibilityIdentifier("today-weekly-schedule-row-\(row.id)")
                }
            }
        }
        .todayDashboardCard()
        // Weekly rows are independently addressable schedule items; do not
        // flatten them into the card's summary element.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-weekly-schedule-card")
        .accessibilityLabel(String(format: String(localized: "This Week: %@"), localizedCount(schedule.scheduledTaskCount, one: "%d task scheduled", other: "%d tasks scheduled")))
        .accessibilityValue(localizedCount(schedule.unscheduledTaskCount, one: "%d task needs scheduling", other: "%d tasks need scheduling"))
    }
}

/// Shown only while a connected service has something to report. An empty
/// "no changes" card would spend space on the absence of news.
struct TodayExternalActivityCard: View {
    let externalActivity: TodayExternalActivityModel

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("External changes")
                .font(SuisuiTypography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(externalActivity.rows, id: \.id) { row in
                externalActivityRow(row)
                if row.id != externalActivity.rows.last?.id {
                    Divider().padding(.leading, 42)
                }
            }
        }
        .todayDashboardCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-external-activity")
    }

    private func externalActivityRow(_ row: TodayExternalActivitySummaryRow) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: systemImage(for: row.service))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                Text(row.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, SuisuiSpacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(row.id)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private func systemImage(for service: TodayIntegrationService) -> String {
        switch service {
        case .calendar:
            "calendar"
        case .slack:
            "bubble.left.and.bubble.right"
        }
    }
}
