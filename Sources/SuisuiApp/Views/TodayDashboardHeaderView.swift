import SuisuiCore
import SwiftUI

struct TodayDashboardHeaderView: View {
    let header: TodayDashboardHeaderSnapshot
    let weather: TodayWeatherSnapshot
    let overdueCount: Int

    var body: some View {
        // The switcher above already says "Today", so the title says which day.
        SuisuiScreenHeader(verbatim: header.title, subtitle: header.greeting) {
            TodayDashboardWeatherView(weather: weather)
        }
        // Keep weather attribution/retry as separate VoiceOver controls. A
        // combined parent would swallow those actions into the header label.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-dashboard-header")
        .accessibilityLabel(
            String(
                format: String(localized: "Suisui Today: %@. %@. %@. %@. %@. %@"),
                header.title,
                header.greeting,
                localizedTaskCount(header.taskCount),
                scheduledTodayLabel,
                overdueLabel,
                weather.accessibilityLabel
            )
        )
    }

    private var overdueLabel: String {
        localizedDisplay("%d overdue", overdueCount)
    }

    private var scheduledTodayLabel: String {
        localizedCount(
            header.scheduledTaskCount,
            one: "%d task scheduled today",
            other: "%d tasks scheduled today"
        )
    }
}

private struct TodayDashboardWeatherView: View {
    let weather: TodayWeatherSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(weather.title, systemImage: "cloud.sun")
                .font(SuisuiTypography.metadata.weight(.medium))
            Text(weather.detail)
                .font(SuisuiTypography.metadata)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let attribution = weather.attribution,
               let legalURL = URL(string: weather.attributionURL ?? "https://weatherkit.apple.com/legal-attribution.html") {
                Link(destination: legalURL) {
                    Text(attribution)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .underline()
                }
                // A credit line, not an action of this screen.
                .buttonStyle(.plain)
                .accessibilityIdentifier("today-weather-attribution")
                .accessibilityHint(String(localized: "Opens Apple Weather attribution and legal information."))
            }
            if weather.isStale || weather.state == .failed {
                Button(String(localized: "Retry weather")) {
                    NotificationCenter.default.post(name: .suisuiWeatherLocationDidChange, object: nil)
                }
                .buttonStyle(.link)
                .accessibilityIdentifier("today-weather-retry")
                .accessibilityHint(String(localized: "Requests the latest weather for the selected location."))
            }
        }
        // Keep the weather summary as a labeled container while retaining the
        // attribution link and retry button as independently discoverable
        // controls for VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(weather.accessibilityLabel)
        .accessibilityIdentifier("today-weather")
    }
}
