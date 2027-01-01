import SuisuiCore
import SwiftUI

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
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-external-activity")
    }

    private func externalActivityRow(_ row: TodayExternalActivitySummaryRow) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: systemImage(for: row.service))
                .font(.title3)
                .foregroundStyle(SuisuiBrand.soloBlue)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.body.weight(.semibold))
                Text(row.detail)
                    .font(.body)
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
