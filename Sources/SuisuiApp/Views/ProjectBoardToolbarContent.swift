import SuisuiCore
import SwiftUI

/// The whole navigation of the app: back, three places, search, details, and
/// one menu that holds everything else.
struct ProjectBoardToolbarContent: ToolbarContent {
    let context: ProjectBoardToolbarContext
    let route: BoardRoute
    let backTitle: String?
    /// Names fit beside the symbols only when the window has room for them.
    let showsNames: Bool
    let inboxCount: Int
    let needsAttentionCount: Int
    let undoFeedback: String?
    let isInspectorPresented: Bool
    let canSyncGoogleCalendar: Bool
    let googleCalendarSyncHelp: String
    let onBack: () -> Void
    let onOpen: (BoardRoute) -> Void
    let onOpenSearch: () -> Void
    let onToggleInspector: () -> Void
    let onExportTasks: () -> Void
    let onImportTasks: () -> Void
    let onRequestGoogleCalendarSync: () -> Void
    let onReviewTaskAutomation: () -> Void
    let onToggleTerminal: () -> Void

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        if let backTitle {
            // Two items instead of one that changes: a toolbar item keeps the
            // width it was first given, so a name added later would be cut off.
            if showsNames {
                ToolbarItem(placement: .navigation) { backButton(to: backTitle, showsName: true) }
            } else {
                ToolbarItem(placement: .navigation) { backButton(to: backTitle, showsName: false) }
            }
        }

        if let undoFeedback {
            ToolbarItem(placement: .navigation) {
                Label {
                    Text(verbatim: undoFeedback)
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("project-board-undo-feedback")
            }
        }

        ToolbarItem(placement: .principal) {
            ProjectBoardPlaceSwitcher(
                current: ProjectBoardPlace.containing(route),
                showsSymbols: showsNames,
                onOpen: onOpen
            )
        }

        ToolbarItem(placement: .primaryAction) {
            Button(action: onOpenSearch) {
                Label("Search", systemImage: "magnifyingglass")
            }
            .help("Opens the command palette.")
            .accessibilityHint("Opens the command palette.")
            .accessibilityIdentifier("project-board-search")
        }

        if context.showsInspectorToggle {
            ToolbarItem(placement: .primaryAction) {
                Button(action: onToggleInspector) {
                    Label("Details", systemImage: "sidebar.trailing")
                }
                .help(isInspectorPresented ? "Hide Details" : "Show Details")
                .accessibilityIdentifier("project-board-inspector-toggle")
            }
        }

        ToolbarItem(placement: .primaryAction) {
            moreMenu
        }
    }

    private func backButton(to title: String, showsName: Bool) -> some View {
        Button(action: onBack) {
            HStack(spacing: SuisuiSpacing.xs) {
                Image(systemName: "chevron.backward")
                    .accessibilityHidden(true)
                if showsName {
                    Text(verbatim: title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 140)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .help(localizedDisplay("Back to \(title)"))
        .accessibilityLabel(Text(verbatim: localizedDisplay("Back to \(title)")))
        .accessibilityIdentifier("project-board-back")
    }

    /// Everything that is not needed on an ordinary day. Lists come first, then
    /// the tools, then Settings, in the same order as the menu bar.
    private var moreMenu: some View {
        Menu {
            Section {
                ForEach(ProjectBoardDeepScreen.allCases) { screen in
                    Button {
                        onOpen(screen.route)
                    } label: {
                        Label(title(of: screen), systemImage: screen.systemImage)
                    }
                    .accessibilityIdentifier("project-board-open-\(screen.rawValue)")
                }
            }

            Section {
                if context.showsIntegrations {
                    Button(action: onExportTasks) {
                        Label("Export Tasks", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("project-board-export-tasks")

                    Button(action: onImportTasks) {
                        Label("Import Tasks", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("project-board-import-tasks")

                    Button(action: onRequestGoogleCalendarSync) {
                        Label("Google Calendar Sync", systemImage: "calendar.badge.plus")
                    }
                    .disabled(!canSyncGoogleCalendar)
                    .help(googleCalendarSyncHelp)
                    .accessibilityIdentifier("project-board-google-calendar-sync")
                }

                if context.showsAutomation {
                    Button(action: onReviewTaskAutomation) {
                        Label("Review Task Automation", systemImage: "sparkles")
                    }
                    .help("Review Task Automation: prepares review-only task automation from the configured priority, due-date, cadence, and daily budget settings")
                    .accessibilityHint("Prepares review-only task automation from the configured priority, due-date, cadence, and daily budget settings.")
                    .accessibilityIdentifier("project-board-task-auto-execution-review")
                }

                if context.showsDeveloperTerminal {
                    Button(action: onToggleTerminal) {
                        Label("Terminal", systemImage: "terminal")
                    }
                    .accessibilityIdentifier("project-board-terminal-toggle")
                }
            }

            Section {
                Button {
                    onOpen(.settings)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("project-board-open-settings")
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .help("More")
        .accessibilityLabel("More")
        .accessibilityIdentifier("project-board-more-menu")
    }

    /// Only work that waits for the person is counted.
    private func title(of screen: ProjectBoardDeepScreen) -> String {
        let count = switch screen {
        case .inbox: inboxCount
        case .pendingActions: needsAttentionCount
        case .completed, .automationActivity: 0
        }
        let title = localizedDisplay(screen.title)
        return count > 0 ? "\(title) (\(count))" : title
    }
}

/// Three places, always in the same order, always visible. Plain buttons and not
/// a segmented picker: choosing the place you are already in has to bring you
/// back from one of its deeper screens, which a picker ignores.
struct ProjectBoardPlaceSwitcher: View {
    let current: ProjectBoardPlace?
    let showsSymbols: Bool
    let onOpen: (BoardRoute) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ProjectBoardPlace.allCases) { place in
                let isCurrent = place == current
                Button {
                    onOpen(place.route)
                } label: {
                    HStack(spacing: SuisuiSpacing.xs) {
                        if showsSymbols {
                            Image(systemName: place.systemImage)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: localizedDisplay(place.title))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background {
                        if isCurrent {
                            Capsule().fill(Color.primary.opacity(0.1))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                .accessibilityIdentifier("place-\(place.rawValue)")
            }
        }
        .padding(.horizontal, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(LocalizedStringKey("Primary navigation")))
        .accessibilityIdentifier("project-board-places")
    }
}
