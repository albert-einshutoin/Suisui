import SuisuiCore
import SwiftUI

/// The day's timeline, and a connection only while it needs the user.
struct TodayDashboardRailView: View {
    let dashboard: TodayDashboardSnapshot
    let blocks: [WeeklyScheduleBlock]
    let events: [ExternalScheduleEvent]
    let toggleCompletion: (Int64) -> Void
    let openTask: (Int64) -> Void
    let openSchedule: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            TodayDayFlowView(
                blocks: blocks,
                events: events,
                workload: dashboard.workload,
                toggleCompletion: toggleCompletion,
                openTask: openTask,
                openSchedule: openSchedule
            )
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
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                NotificationCenter.default.post(name: .suisuiOpenBoardSettings, object: nil)
            } label: {
                Label("Open Settings", systemImage: "gearshape")
            }
            .accessibilityHint("Opens Settings to manage this connection. It does not start sync or send messages.")
        }
        .soloCard()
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
