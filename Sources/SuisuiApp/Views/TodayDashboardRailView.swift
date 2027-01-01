import SuisuiCore
import SwiftUI

/// Capacity and the week ahead: context for the day's decision, never a second
/// place to act. Connections appear only when they need the user.
struct TodayDashboardRailView: View {
    let dashboard: TodayDashboardSnapshot
    let presentsCardsHorizontally: Bool

    var body: some View {
        let layout: AnyLayout = presentsCardsHorizontally
            ? AnyLayout(HStackLayout(alignment: .top, spacing: SuisuiSpacing.lg))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: SuisuiSpacing.lg))
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            layout {
                TodayWorkloadCard(workload: dashboard.workload)
                TodayDashboardWeeklyScheduleCard(schedule: dashboard.weeklySchedule)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if dashboard.integrations.calendar.needsAttention {
                TodayIntegrationCard(integration: dashboard.integrations.calendar)
            }
            if dashboard.integrations.slack.needsAttention {
                TodayIntegrationCard(integration: dashboard.integrations.slack)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private extension TodayIntegrationSnapshot {
    /// A connection the user never set up is not a problem to solve on Today;
    /// it stays in Settings. Only a stalled one interrupts the day.
    var needsAttention: Bool {
        switch state {
        case .permissionPending, .failed: true
        case .notConnected, .connected, .syncing, .synced: false
        }
    }
}

struct TodayIntegrationCard: View {
    let integration: TodayIntegrationSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label(integration.title, systemImage: systemImage)
                .font(SuisuiTypography.sectionTitle)
            Text(integration.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                NotificationCenter.default.post(name: .suisuiOpenBoardSettings, object: nil)
            } label: {
                Label("Open Settings", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
            .font(.caption.weight(.semibold))
            .accessibilityHint("Opens Settings to manage this connection. It does not start sync or send messages.")
        }
        .todayDashboardCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(integration.accessibilityLabel)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    private var accessibilityIdentifier: String {
        integration.service == .calendar ? "today-calendar-card" : "today-slack-card"
    }

    private var systemImage: String {
        switch integration.state {
        case .notConnected:
            integration.service == .calendar ? "calendar.badge.exclamationmark" : "bubble.left.and.bubble.right"
        case .permissionPending:
            "lock.badge.clock"
        case .connected:
            "checkmark.circle"
        case .syncing:
            "arrow.triangle.2.circlepath"
        case .synced:
            "checkmark.circle"
        case .failed:
            "exclamationmark.triangle"
        }
    }
}

struct TodayWorkloadCard: View {
    let workload: TodayWorkloadSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("Today's Workload", systemImage: "gauge.with.dots.needle.50percent")
                .font(SuisuiTypography.sectionTitle)
            HStack(spacing: SuisuiSpacing.md) {
                ZStack {
                    Circle()
                        .stroke(.quaternary, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: min(workload.ratio, 1))
                        .stroke(workload.isOverCapacity ? .orange : SuisuiBrand.soloBlue, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(workload.ratio * 100))%")
                        .font(.caption.monospacedDigit())
                }
                .frame(width: 86, height: 86)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                    Text("\(hours(workload.plannedMinutes)) / \(hours(workload.capacityMinutes))")
                        .font(.headline.monospacedDigit())
                    Text(localizedCount(workload.plannedTaskCount, one: "%d task planned", other: "%d tasks planned"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Label(String(format: String(localized: "Scheduled: %@"), hours(workload.scheduledMinutes)), systemImage: "calendar")
                .font(.caption)
            Label(String(format: String(localized: "Focus blocks: %@"), hours(workload.focusTaskBlockMinutes)), systemImage: "target")
                .font(.caption)
            if workload.isOverCapacity {
                Label(
                    String(format: String(localized: "Over capacity by %@."), hours(workload.plannedMinutes - workload.capacityMinutes)),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
            }
        }
        .frame(minHeight: TodayDashboardLayoutMetrics.railWidgetMinHeight, alignment: .topLeading)
        .todayDashboardCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today-workload-card")
        .accessibilityLabel(String(format: String(localized: "Workload: %@ of %@ planned."), hours(workload.plannedMinutes), hours(workload.capacityMinutes)))
        .accessibilityValue(workload.isOverCapacity
            ? String(format: String(localized: "Over capacity by %@."), hours(workload.plannedMinutes - workload.capacityMinutes))
            : String(format: String(localized: "Scheduled: %@. Focus blocks: %@."), hours(workload.scheduledMinutes), hours(workload.focusTaskBlockMinutes)))
    }

    private func hours(_ minutes: Int) -> String {
        if minutes.isMultiple(of: 60) {
            return String(format: String(localized: "%d h"), minutes / 60)
        }
        return String(format: String(localized: "%.1f h"), Double(minutes) / 60)
    }
}
