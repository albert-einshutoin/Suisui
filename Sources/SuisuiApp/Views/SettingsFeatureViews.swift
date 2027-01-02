import AppKit
import SuisuiCore
import SuisuiGoogleCalendarRuntime
import SwiftUI

enum SettingsFeatureLoadState<Value> {
    case loading
    case unavailable
    case loaded(Value)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

@MainActor
struct SettingsOverviewFeatureView: View {
    let dependencies: SettingsOverviewDependencies

    var body: some View {
        Form {
            Section("Status Overview") {
                SettingsStatusOverviewView(
                    groups: dependencies.groups,
                    performAction: dependencies.performReadinessAction
                )

                Button {
                    // The rerun request is owned by the app-level coordinator so
                    // it works even when no Project Board window is mounted and
                    // never opens more than one onboarding sheet.
                    dependencies.rerunOnboarding()
                } label: {
                    Label("Run Setup Again", systemImage: "arrow.clockwise.circle")
                }
                .accessibilityIdentifier("settings-run-onboarding")
                .accessibilityHint("Reopens onboarding to review current provider and permission readiness.")
            }

            if dependencies.showAdvanced {
                Section("Pro Value") {
                    ProValueOverviewRow(
                        syncStatusLabel: dependencies.syncStatusLabel,
                        syncValueLabel: dependencies.syncValueLabel,
                        syncBoundaryLabel: dependencies.syncBoundaryLabel,
                        syncTone: dependencies.syncTone,
                        mcpStatusLabel: dependencies.mcpStatusLabel,
                        mcpValueLabel: dependencies.mcpValueLabel,
                        mcpBoundaryLabel: dependencies.mcpBoundaryLabel,
                        mcpTone: dependencies.mcpTone
                    )
                }
            }

            Section("Advanced") {
                Toggle("Show advanced settings", isOn: dependencies.$showAdvanced)
                    .accessibilityIdentifier("settings-show-advanced-toggle")
                    .accessibilityHint("Reveals the MCP and Sync tabs and advanced AI options.")

                Text("Reveals MCP, Sync, and managed billing controls.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

        }
        .formStyle(.grouped)
    }
}

@MainActor
struct SettingsAppearanceFeatureView: View {
    let context: SettingsAppearanceDependencies

    var body: some View {
        Form {
            SettingsAppearanceSection(appearancePreference: context.$appearancePreference, languagePreference: context.$languagePreference)
        }
        .formStyle(.grouped)
    }
}

@MainActor
struct SettingsOverviewDependencies {
    let groups: [SettingsReadinessRowGroup]
    @Binding var showAdvanced: Bool
    let syncStatusLabel: String
    let syncValueLabel: String
    let syncBoundaryLabel: String
    let syncTone: SettingsStatusTone
    let mcpStatusLabel: String
    let mcpValueLabel: String
    let mcpBoundaryLabel: String
    let mcpTone: SettingsStatusTone
    let performReadinessAction: (SettingsReadinessAction) -> Void
    let rerunOnboarding: () -> Void
}

@MainActor
struct SettingsAppearanceDependencies {
    @Binding var appearancePreference: SuisuiAppearancePreference
    @Binding var languagePreference: AppLanguagePreference
}

struct ProValueOverviewRow: View {
    let syncStatusLabel: String
    let syncValueLabel: String
    let syncBoundaryLabel: String
    let syncTone: SettingsStatusTone
    let mcpStatusLabel: String
    let mcpValueLabel: String
    let mcpBoundaryLabel: String
    let mcpTone: SettingsStatusTone

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Pro unlocks sync and advanced MCP execution", systemImage: "sparkles")
                .font(.body.weight(.semibold))

            Text("Local Project and Task CRUD stays free. Paid paths fail closed before upload or tools/call when entitlement, backend, policy, or approval is missing.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ProValueOverviewItem(
                        title: "Sync",
                        statusLabel: syncStatusLabel,
                        valueLabel: syncValueLabel,
                        boundaryLabel: syncBoundaryLabel,
                        tone: syncTone,
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    Divider()
                    ProValueOverviewItem(
                        title: "MCP Execution",
                        statusLabel: mcpStatusLabel,
                        valueLabel: mcpValueLabel,
                        boundaryLabel: mcpBoundaryLabel,
                        tone: mcpTone,
                        systemImage: "point.3.connected.trianglepath.dotted"
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    ProValueOverviewItem(
                        title: "Sync",
                        statusLabel: syncStatusLabel,
                        valueLabel: syncValueLabel,
                        boundaryLabel: syncBoundaryLabel,
                        tone: syncTone,
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    Divider()
                    ProValueOverviewItem(
                        title: "MCP Execution",
                        statusLabel: mcpStatusLabel,
                        valueLabel: mcpValueLabel,
                        boundaryLabel: mcpBoundaryLabel,
                        tone: mcpTone,
                        systemImage: "point.3.connected.trianglepath.dotted"
                    )
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings-pro-value-overview-row")
        .accessibilityLabel("Pro value overview")
        .accessibilityValue("\(syncStatusLabel). \(syncBoundaryLabel). \(mcpStatusLabel). \(mcpBoundaryLabel)")
    }
}

struct ProValueOverviewItem: View {
    let title: String
    let statusLabel: String
    let valueLabel: String
    let boundaryLabel: String
    let tone: SettingsStatusTone
    let systemImage: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(tone.color)
                .frame(width: 18)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(localizedDisplay(title))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)

                Text(localizedSettingsDisplay(statusLabel))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(tone.color)
                    .lineLimit(1)

                Text(localizedSettingsDisplay(valueLabel))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Label(localizedSettingsDisplay(boundaryLabel), systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue("\(localizedSettingsDisplay(statusLabel)), \(localizedSettingsDisplay(boundaryLabel))")
    }
}

struct LocalizedValueLabeledContent: View {
    let title: LocalizedStringKey
    let value: String

    init(_ title: LocalizedStringKey, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        LabeledContent {
            Text(localizedSettingsDisplay(value))
        } label: {
            Text(title)
        }
    }
}

/// Save state and the result of the last change, below every category. Edits are
/// kept only after saving, so the one Save button stays in view until then.
struct SettingsNoticeBar: View {
    @ObservedObject var settingsViewModel: AppSettingsViewModel
    @State private var successNotice: String?
    @State private var successSequence = 0

    var body: some View {
        // A real container: modifiers on an empty Group never subscribe.
        VStack(spacing: 0) {
            if showsContent {
                VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                    if let errorMessage = settingsViewModel.errorMessage {
                        notice(errorMessage, tone: .danger)
                    } else if let successNotice, !settingsViewModel.hasUnsavedChanges {
                        notice(successNotice, tone: .ready)
                    }
                    if settingsViewModel.hasUnsavedChanges {
                        HStack(spacing: SuisuiSpacing.md) {
                            Text("Your changes aren't saved yet.")
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Save Settings") {
                                settingsViewModel.saveSettings()
                            }
                            .buttonStyle(.suisuiPrimary)
                            .keyboardShortcut("s")
                            .accessibilityIdentifier("settings-save-button")
                            .accessibilityHint("Persists non-secret settings to local UserDefaults.")
                        }
                    }
                }
                .padding(.vertical, SuisuiSpacing.md)
                .suisuiPageColumn()
                .background(SuisuiSurface.canvas)
            }
        }
        .onReceive(settingsViewModel.$successMessage.dropFirst()) { message in
            successNotice = message
            successSequence += 1
            announce(message)
        }
        .onReceive(settingsViewModel.$errorMessage.dropFirst(), perform: announce)
        .task(id: successSequence) {
            // Errors stay until the next change; a confirmation needs no dismissal.
            guard successNotice != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            successNotice = nil
        }
    }

    private var showsContent: Bool {
        settingsViewModel.hasUnsavedChanges || settingsViewModel.errorMessage != nil || successNotice != nil
    }

    private func announce(_ message: String?) {
        guard let message else { return }
        AccessibilityNotification.Announcement(localizedSettingsDisplay(message)).post()
    }

    private func notice(_ message: String, tone: SettingsStatusTone) -> some View {
        Label(localizedSettingsDisplay(message), systemImage: tone.systemImage)
            .font(.body)
            .foregroundStyle(tone.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings-notice")
    }
}

enum SettingsStatusTone {
    case ready
    case warning
    case danger
    case neutral

    var color: Color {
        switch self {
        case .ready:
            SuisuiTone.positive.color
        case .warning:
            SuisuiTone.caution.color
        case .danger:
            SuisuiTone.danger.color
        case .neutral:
            SuisuiTone.neutral.color
        }
    }

    var systemImage: String {
        switch self {
        case .ready:
            "checkmark.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .danger:
            "xmark.octagon.fill"
        case .neutral:
            "circle.dashed"
        }
    }
}
