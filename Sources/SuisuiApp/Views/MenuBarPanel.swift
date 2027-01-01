import SuisuiCore
import SwiftUI

struct MenuBarPanel: View {
    @Environment(\.openWindow) private var openWindow

    @ObservedObject var controller: MenuBarSummaryController
    @ObservedObject var quickCaptureController: MenuBarQuickCaptureController
    @ObservedObject var sceneCoordinator: ProjectBoardSceneCoordinator
    @State private var quickCapture = QuickCaptureDraft()

    private var viewModel: MenuBarSummaryViewModel {
        controller.viewModel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            headerRow

            quickCaptureSection

            summarySection

            if let errorMessage = controller.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(SuisuiTone.attention.color)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            windowShortcutsRow

            if viewModel.hasRecentProjects {
                recentProjectsSection
            }
        }
        .padding(SuisuiSpacing.lg)
        .frame(width: 320)
        .task {
            controller.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .suisuiProjectBoardDidChange)) { _ in
            controller.refresh()
        }
    }

    private var headerRow: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Text("Suisui")
                .font(.headline)

            Spacer()

            Button {
                open(.settings)
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Open Settings")
            .accessibilityIdentifier("menu-bar-settings-link")
        }
    }

    private var quickCaptureSection: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack(spacing: SuisuiSpacing.sm) {
                TextField("Quick add to Inbox", text: $quickCapture.input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addQuickCapture)
                    .accessibilityIdentifier("menu-bar-quick-capture-title")
                    .accessibilityLabel("Quick add to Inbox")
                    .accessibilityHint("Creates a local Inbox task without opening the Project Board.")

                Button(action: addQuickCapture) {
                    Label("Add", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderedProminent)
                .disabled(quickCapture.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: [.command])
                .help("Add to Inbox")
                .accessibilityIdentifier("menu-bar-quick-capture-button")
                .accessibilityHint("Adds the typed item to the local Inbox.")
            }

            QuickCaptureDatePreview(capture: $quickCapture, accessibilityPrefix: "menu-bar-quick-capture")

            if let errorMessage = quickCaptureController.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(SuisuiTone.attention.color)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summarySection: some View {
        Button {
            open(.primary(.today))
        } label: {
            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                ForEach(viewModel.rows) { row in
                    SummaryRow(row: row)
                }

                if let emptyStateLabel = controller.emptyStateLabel {
                    Text(emptyStateLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Label("Open Today", systemImage: "chevron.right.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .soloCard()
        .help("Open Today")
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("menu-bar-open-work")
        .accessibilityLabel("Open Today")
        .accessibilityHint("Opens the Today list on the Project Board.")
    }

    private func open(_ route: BoardRoute) {
        // A broadcast is claimed atomically by one registered board. The
        // persisted value remains only the initial route for a new window.
        sceneCoordinator.openInActiveSceneOrRequestNew(route: route) {
            openWindow(id: "project-board")
        }
    }

    private var windowShortcutsRow: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Button {
                open(.voiceCommand)
            } label: {
                Label("Secretary", systemImage: "person.crop.circle")
                    .frame(maxWidth: .infinity)
            }

            Button {
                open(.review(.schedule))
            } label: {
                Label("Schedule", systemImage: "calendar")
                    .frame(maxWidth: .infinity)
            }

            Button {
                open(.review(.assistantQueue))
            } label: {
                Label("Pending", systemImage: "checkmark.shield")
                    .frame(maxWidth: .infinity)
            }
            .help("Open Pending Actions")
            .accessibilityLabel("Pending Actions")
        }
        .controlSize(.large)
    }

    private var recentProjectsSection: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            Text("Recent Projects")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(viewModel.summary.recentProjects) { project in
                Button {
                    open(.project(project.id))
                } label: {
                    Label(project.title, systemImage: "folder")
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(project.title)
                .accessibilityIdentifier("menu-bar-recent-project-\(project.id)")
            }
        }
    }

    private func addQuickCapture() {
        let title = quickCapture.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return
        }

        if quickCaptureController.createInboxTask(quickCapture.draft) != nil {
            quickCapture = QuickCaptureDraft()
            controller.refresh()
        }
    }
}

private struct SummaryRow: View {
    let row: MenuBarSummaryRow

    var body: some View {
        HStack {
            Label(row.title, systemImage: row.systemImage)
                .font(.callout)
            Spacer()
            SuisuiStatusChip(
                text: row.value,
                tone: row.tone == .attention ? .attention : .neutral
            )
        }
    }
}
