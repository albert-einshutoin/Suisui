import SuisuiCore
import Dispatch
import os
import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
#endif

enum ProjectBoardWindowMetrics {
    // Widths come from CockpitLayoutPolicy so launch, minimum and page shapes
    // stay on one ladder.
    static let defaultWidth = CGFloat(CockpitLayoutPolicy.defaultLaunchWindowWidth)
    static let defaultHeight: CGFloat = 760
    static let minWidth = CGFloat(CockpitLayoutPolicy.minimumWindowWidth)
    static let minHeight: CGFloat = 520
}

enum ProjectBoardLayoutMetrics {
    static let terminalPanelMinHeight: CGFloat = 220
    static let terminalPanelIdealHeight: CGFloat = 280
    static let terminalPanelMaxHeight: CGFloat = 360
}

private struct DevelopmentAutomationReviewSheet: Identifiable {
    let id: String
    let viewModel: ReviewSessionViewModel
}

private struct ProjectBoardDestinationPersistenceSuppression: Equatable {
    let destination: ProjectBoardSidebarDestination?
}

struct ProjectBoardMissedTaskFollowUpDateProvider: DateProvider {
    private let visualEvidenceReferenceDate: Date?

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        visualEvidenceReferenceDate = VisualEvidenceRuntimeContext(
            environment: environment
        )?.referenceInstant
    }

    var now: Date {
        // Production launches retain the real system clock. Only the complete
        // visual-evidence context pins missed-task suggestions, preventing a
        // hosted run's weekday from rewriting deterministic queue content.
        visualEvidenceReferenceDate ?? SystemDateProvider().now
    }
}

struct ProjectBoardView: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var settingsViewModel: AppSettingsViewModel
    @ObservedObject private var shortcutSettingsViewModel: ShortcutSettingsViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var viewModel: ProjectBoardViewModel
    @ObservedObject private var sceneCoordinator: ProjectBoardSceneCoordinator
    private let sceneID: UUID
    private let restoresPrimaryPresentationState: Bool
    private let taskAutomationSettings: () -> TaskAutoExecutionSettings
    private let appSettings: () -> AppSettings
    private let smartListStore: (any SmartListStore)?
    private let commandPaletteContentSearch: CommandPaletteContentSearch?
    private let developmentAutomationReviewSession: (ActionPlan) -> ReviewSessionViewModel
    @AppStorage(ProjectBoardSelectionPersistence.storageKey) private var initialRouteRawValue = ProjectBoardSelectionPersistence.defaultRawValue
    @AppStorage(SuisuiAppearancePreference.storageKey) private var appearancePreference: SuisuiAppearancePreference = .system
    @AppStorage(AppLanguagePreference.storageKey) private var languagePreference: AppLanguagePreference = .system
    @SceneStorage(ProjectBoardScenePersistence.routeStorageKey) private var currentSceneRouteRawValue = ""
    @SceneStorage("projectBoard.userRequestedInspector") private var userRequestedInspector = false
    @AppStorage("projectBoard.primary.userRequestedInspector") private var primaryUserRequestedInspector = false
    @State private var displayMode: ProjectBoardDisplayMode = .board
    @State private var selectedDestination: ProjectBoardSidebarDestination? = .today
    @State private var projectBoardWindowWidth: CGFloat = 0
    @State private var allowsCompactInspectorPresentation = false
    @State private var isCompactInspectorSheetPresented = false
    @State private var projectInspectorDevelopmentContext = ProjectInspectorDevelopmentContext()
    /// The conversation is a companion to whatever is on screen, never a place
    /// of its own, so opening it leaves the route untouched.
    @State private var isConversationPresented = false
    @State private var trail = ProjectBoardTrail()
    @State private var isTerminalPanelPresented = false
    @State private var isExportingTaskInterop = false
    @State private var isImportingTaskInterop = false
    @State private var isGoogleCalendarSyncApprovalPresented = false
    /// Custom smart list awaiting delete confirmation. Smart list deletes have
    /// no Undo path, and every trigger is a menu item that closes on click.
    @State private var pendingSmartListDeletion: SmartList?
    @State private var developmentAutomationReviewSheet: DevelopmentAutomationReviewSheet?
    @State private var taskInteropExportDocument = TaskInteropFileDocument(data: Data())
    @State private var isCommandPaletteVisible = false
    @State private var knowledgePreview: KnowledgeFramePreview?
    @State private var selectedSmartListID: String?
    @State private var savedSmartLists: [SmartList] = []
    @State private var isPresentingSmartListEditor = false
    @State private var transientBoardRoute: BoardRoute?
    /// Onboarding first capture claimed by this window's applied open request.
    @State private var secretaryHandoff: SecretaryHandoff?
    /// Kept while the panel is closed, so the conversation is still there.
    @State private var conversation: VoiceCaptureViewModel?
    @StateObject private var composer = SuisuiComposerModel()
    /// Real detail width, needed only while the wide inspector shares the window.
    @State private var measuredDetailWidth: CGFloat = 0
    @State private var catchUpFocusRevision = 0
    @State private var consumedCatchUpFocusRevision = 0
    @State private var activeBoardRouteFocus: BoardRouteFocus?
    @State private var pendingDestinationPersistenceSuppression: ProjectBoardDestinationPersistenceSuppression?
    // Palette content hits reveal their task after the destination switch
    // settles, because applySelectedDestination clears task selection.
    @State private var pendingCommandPaletteRevealTaskID: Int64?
    @State private var pendingReviewTarget: TaskReviewDestination?

    init(
        viewModel: ProjectBoardViewModel,
        settingsViewModel: AppSettingsViewModel,
        shortcutSettingsViewModel: ShortcutSettingsViewModel,
        sceneID: UUID,
        restoresPrimaryPresentationState: Bool,
        sceneCoordinator: ProjectBoardSceneCoordinator = .shared,
        taskAutomationSettings: @escaping () -> TaskAutoExecutionSettings = { .default },
        appSettings: @escaping () -> AppSettings = { .default },
        smartListStore: (any SmartListStore)? = AppRuntimeFactory.makeSmartListStoreIfAvailable(),
        commandPaletteContentSearch: CommandPaletteContentSearch? = CommandPaletteContentSearchFactory.make(),
        developmentAutomationReviewSession: @escaping (ActionPlan) -> ReviewSessionViewModel
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        _settingsViewModel = ObservedObject(wrappedValue: settingsViewModel)
        _shortcutSettingsViewModel = ObservedObject(wrappedValue: shortcutSettingsViewModel)
        _sceneCoordinator = ObservedObject(wrappedValue: sceneCoordinator)
        self.sceneID = sceneID
        self.restoresPrimaryPresentationState = restoresPrimaryPresentationState
        self.taskAutomationSettings = taskAutomationSettings
        self.appSettings = appSettings
        self.smartListStore = smartListStore
        self.commandPaletteContentSearch = commandPaletteContentSearch
        self.developmentAutomationReviewSession = developmentAutomationReviewSession
    }

    var body: some View {
        projectBoardOverlayChrome
    }

    private var projectBoardNavigationShell: some View {
        GeometryReader { proxy in
            let panelWidth = conversationPanelWidth(in: proxy.size.width)
            ZStack(alignment: .topTrailing) {
                projectBoardCanvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.trailing, conversationCoversCanvas ? 0 : panelWidth)
                    // Only the panel slides. Animating the width of the work
                    // beside it would lay the whole board out on every frame.
                    .transaction(value: isConversationPresented) { $0.animation = nil }
                    // Covered work stays alive with its scroll position and
                    // half-typed text, but nothing can reach it.
                    .opacity(conversationCoversCanvas ? 0 : 1)
                    .allowsHitTesting(!conversationCoversCanvas)
                    .accessibilityHidden(conversationCoversCanvas)

                if isConversationPresented {
                    conversationPanel
                        .frame(width: panelWidth)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isConversationPresented)
        }
        .frame(
            minHeight: ProjectBoardWindowMetrics.minHeight,
            alignment: .topLeading
        )
        .environment(\.cockpitAuthoritativeContentWidth, cockpitAuthoritativeContentWidth)
        .inspector(isPresented: wideInspectorBinding) {
            inspectorContent
                .inspectorColumnWidth(min: 240, ideal: Self.inspectorIdealWidth, max: 420)
        }
    }

    @MainActor
    /// The screen for the current route and the field that is always under it.
    private var projectBoardCanvas: some View {
        VStack(spacing: 0) {
            Group {
                if case .fatal(let message, let canRetry) = viewModel.errorPresentation {
                    VStack(spacing: 12) {
                        ContentUnavailableView(
                            "Project Board Unavailable",
                            systemImage: "exclamationmark.triangle",
                            description: Text(localizedSettingsDisplay(message))
                        )
                        if canRetry {
                            Button("Retry") {
                                viewModel.retryCurrentFailure()
                            }
                            .accessibilityIdentifier("project-board-load-retry")
                        }
                    }
                } else {
                    routedProjectBoardContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if case .inline(let message, _) = viewModel.rootErrorPresentation {
                Divider()
                HStack(spacing: 10) {
                    Label(localizedSettingsDisplay(message), systemImage: "exclamationmark.triangle")
                        .font(.body)
                        .foregroundStyle(SuisuiTone.danger.color)
                        .accessibilityIdentifier("project-board-inline-error")
                    Spacer(minLength: 8)
                    if let actionLabel = viewModel.failureActionLabel {
                        Button(actionLabel, systemImage: "arrow.clockwise") {
                            viewModel.retryCurrentFailure()
                        }
                        .accessibilityIdentifier("project-board-inline-error-retry")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            if let composerPlace {
                SuisuiComposer(
                    place: composerPlace,
                    model: composer,
                    viewModel: viewModel,
                    onOpenInbox: { navigateWithinScene(to: .primary(.inbox)) },
                    onTalk: openVoiceCommandFromBoardContext,
                    onAsk: askInConversation,
                    spansRail: composerSpansRail
                )
            }

            if isTerminalPanelPresented && projectBoardToolbarContext.showsDeveloperTerminal {
                Divider()
                EmbeddedTerminalPanel(
                    workingDirectory: terminalWorkingDirectory,
                    isPresented: $isTerminalPanelPresented
                )
                .frame(
                    minHeight: ProjectBoardLayoutMetrics.terminalPanelMinHeight,
                    idealHeight: ProjectBoardLayoutMetrics.terminalPanelIdealHeight,
                    maxHeight: ProjectBoardLayoutMetrics.terminalPanelMaxHeight
                )
            }
        }
        .suisuiContentDefaults()
        .environment(\.suisuiComposeTask) { composer.compose($0) }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { measuredDetailWidth = $0 }
        .onChange(of: currentBoardRoute) { previous, _ in
            if previous == .settings { refreshConversationAfterSettings() }
        }
    }

    private var conversationPanel: some View {
        HStack(spacing: 0) {
            if !conversationCoversCanvas {
                Divider()
            }
            VoiceCaptureWorkspaceHost(viewModel: $conversation, handoff: $secretaryHandoff)
                .suisuiContentDefaults()
                .environment(\.suisuiCloseConversation, closeConversation)
                .environment(\.secretaryReplyActions, secretaryReplyActions)
                .environment(\.cockpitAuthoritativeContentWidth, conversationContentWidth)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("conversation-panel")
    }

    private var conversationCoversCanvas: Bool {
        isConversationPresented
            && !CockpitLayoutPolicy.showsConversationBesideCanvas(windowWidth: Double(projectBoardWindowWidth))
    }

    private func conversationPanelWidth(in available: CGFloat) -> CGFloat {
        guard isConversationPresented else { return 0 }
        return conversationCoversCanvas ? available : CGFloat(CockpitLayoutPolicy.conversationWidth)
    }

    private var conversationContentWidth: Double {
        conversationCoversCanvas ? Double(projectBoardWindowWidth) : CockpitLayoutPolicy.conversationWidth
    }

    private func bootstrapProjectBoard() async {
        sceneCoordinator.register(sceneID: sceneID)
        restorePrimaryPresentationStateIfNeeded()
        LaunchPerformanceSignposts.measureFirstBoardLoadOnce {
            viewModel.load()
        }
        LaunchPerformanceMilestones.record("command-ready")
        NotificationCenter.default.post(name: .suisuiProjectBoardCommandReady, object: nil)
        viewModel.scheduleMissedTaskDailyFollowUp(
            settings: appSettings(),
            dateProvider: ProjectBoardMissedTaskFollowUpDateProvider()
        )
        reloadSavedSmartLists()
        restoreSelectedDestinationIfNeeded()
        consumePendingSceneOpenRequests()
        LaunchPerformanceMilestones.record("today-ready")
    }

    private var projectBoardOverlayChrome: some View {
        projectBoardAttachmentChrome
            .overlay {
                ZStack {
                    if isCommandPaletteVisible {
                        CommandPaletteView(
                            projects: commandPaletteProjects,
                            smartLists: commandPaletteSmartLists,
                            contentSearch: commandPaletteContentSearch,
                            onExecute: executeCommandPaletteAction,
                            onDismiss: { isCommandPaletteVisible = false }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                // Brief fade/scale on palette open and close; Reduce Motion makes
                // the palette appear and disappear instantly instead.
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isCommandPaletteVisible)
            }
    }

    private var projectBoardAttachmentChrome: some View {
        projectBoardLifecycleChrome
            .fileExporter(
                isPresented: $isExportingTaskInterop,
                document: taskInteropExportDocument,
                contentType: .json,
                defaultFilename: taskInteropDefaultExportFilename
            ) { result in
                switch result {
                case .success:
                    viewModel.recordTaskInteropExportCompleted()
                case .failure(let error):
                    viewModel.recordTaskInteropFileFailure(error)
                }
            }
            .fileImporter(
                isPresented: $isImportingTaskInterop,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleTaskInteropImport(result)
            }
            .confirmationDialog(
                "Sync due tasks to Google Calendar?",
                isPresented: $isGoogleCalendarSyncApprovalPresented,
                titleVisibility: .visible
            ) {
                Button("Approve Google Calendar Sync") {
                    approveGoogleCalendarSync()
                }
                .accessibilityIdentifier("project-board-google-calendar-sync-approval-confirm")

                Button("Cancel", role: .cancel) {
                    isGoogleCalendarSyncApprovalPresented = false
                }
                .accessibilityIdentifier("project-board-google-calendar-sync-approval-cancel")
            } message: {
                Text("Suisui will create Google Calendar events for due, unfinished tasks. Existing linked tasks are skipped.")
            }
            .confirmationDialog(
                localizedDisplay("Delete this smart list?"),
                isPresented: Binding(
                    get: { pendingSmartListDeletion != nil },
                    set: { isPresented in
                        if !isPresented { pendingSmartListDeletion = nil }
                    }
                ),
                titleVisibility: .visible,
                presenting: pendingSmartListDeletion
            ) { smartList in
                Button(localizedDisplay("Delete Smart List"), role: .destructive) {
                    pendingSmartListDeletion = nil
                    deleteSmartList(smartList)
                }
                .accessibilityIdentifier("project-board-smart-list-delete-confirm")
                Button(localizedDisplay("Cancel"), role: .cancel) {
                    pendingSmartListDeletion = nil
                }
                .accessibilityIdentifier("project-board-smart-list-delete-cancel")
            } message: { smartList in
                Text(verbatim: localizedDisplay(
                    "This removes the smart list “%@”. Tasks are not changed.",
                    smartList.name
                ))
            }
            .sheet(item: $knowledgePreview) { preview in
                KnowledgeFramePreviewView(preview: preview)
            }
            .sheet(item: $developmentAutomationReviewSheet) { sheet in
                ActionReviewPanel(viewModel: sheet.viewModel) {
                    viewModel.clearDevelopmentAutomationReviewPlan()
                    developmentAutomationReviewSheet = nil
                }
                .padding(16)
                .frame(minWidth: 520, minHeight: 360)
                .accessibilityIdentifier("project-development-automation-review-sheet")
            }
            .sheet(isPresented: $isPresentingSmartListEditor) {
                SmartListEditorSheet(
                    onSave: { smartList in
                        saveSmartList(smartList)
                        isPresentingSmartListEditor = false
                    },
                    onCancel: { isPresentingSmartListEditor = false }
                )
            }
    }

    private var projectBoardLifecycleChrome: some View {
        projectBoardToolbarChrome
            .task {
                await bootstrapProjectBoard()
            }
            .onDisappear {
                sceneCoordinator.unregister(sceneID: sceneID)
            }
            .modifier(ProjectBoardTodayRefreshLifecycleModifier {
                viewModel.refreshDerivedReadModels()
            })
            .onReceive(NotificationCenter.default.publisher(for: .suisuiProjectBoardDidChange)) { notification in
                let didReload = viewModel.reloadAfterChange(from: notification.object as? UUID)
                // Re-evaluate follow-up after every change, including one from
                // this scene: missed work can first appear later in the day.
                viewModel.scheduleMissedTaskDailyFollowUp(
                    settings: appSettings(),
                    dateProvider: ProjectBoardMissedTaskFollowUpDateProvider()
                )
                guard didReload else { return }
                restoreSelectedDestinationIfNeeded()
            }
            .onReceive(NotificationCenter.default.publisher(for: .suisuiProjectBoardShortcutRequested)) { notification in
                guard let request = notification.object as? ProjectBoardShortcutRequest,
                      request.sceneID == sceneID else {
                    return
                }
                switch request.action {
                case .commandPalette:
                    isCommandPaletteVisible = true
                case .createTask:
                    composeTaskFromMenu()
                case .createProject:
                    createAndOpenProject()
                case .toggleConversation:
                    isConversationPresented ? closeConversation() : openVoiceCommandFromBoardContext()
                // The menu can lag behind the board, so availability is decided here.
                case .toggleInspector:
                    if projectBoardToolbarContext.showsInspectorToggle {
                        toggleInspectorPresentation()
                    }
                case .toggleTerminal:
                    if projectBoardToolbarContext.showsDeveloperTerminal {
                        isTerminalPanelPresented.toggle()
                    }
                case let .route(route):
                    if route == .voiceCommand {
                        openVoiceCommandFromBoardContext()
                    } else {
                        navigateWithinScene(to: route)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .suisuiVoiceDailyPlanningReviewRequested)) { notification in
                handleVoiceDailyPlanningReviewRequest(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: .suisuiVoiceInboxTriageRequested)) { notification in
                handleVoiceInboxTriageRequest(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: .suisuiAssistantQueueRequested)) { notification in
                handleAssistantQueueOpenRequest(notification)
            }
            .onChange(of: currentBoardRoute) { previousRoute, route in
                trail.move(from: previousRoute, to: route)
            }
            .onChange(of: sceneCoordinator.deliveryRevision) { _, _ in
                consumePendingSceneOpenRequests()
            }
            .onChange(of: restoresPrimaryPresentationState) { _, restoresPrimary in
                if restoresPrimary {
                    restorePrimaryPresentationStateIfNeeded()
                }
            }
            .onChange(of: selectedDestination) { previousDestination, destination in
                allowsCompactInspectorPresentation = false
                if destination != nil {
                    selectedSmartListID = nil
                }
                if let suppression = pendingDestinationPersistenceSuppression,
                   suppression.destination == destination {
                    pendingDestinationPersistenceSuppression = nil
                } else {
                    // A stale suppression can remain when programmatic A -> B -> A
                    // changes coalesce without onChange. A later user destination
                    // differs, clears it here, and persists normally.
                    pendingDestinationPersistenceSuppression = nil
                    if let destination,
                       ProjectBoardSelectionPersistence.environmentOverrideRawValue != nil {
                        transientBoardRoute = validatedRoute(typedRoute(for: destination))
                    } else {
                        persistSelectedDestination(destination)
                    }
                }
                applySelectedDestination(
                    destination,
                    previousDestination: previousDestination
                )
                // Destination changes intentionally clear normal user selection; the
                // env-only override is reapplied so deterministic release evidence
                // can open Inbox with a seeded capture selected.
                applySelectedTaskOverrideIfNeeded()
                applyPendingCommandPaletteRevealIfNeeded()
                if let target = pendingReviewTarget {
                    pendingReviewTarget = nil
                    if destination == .project(target.projectID) { openTaskInspector(target.taskID) }
                }
            }
    }

    private var projectBoardToolbarChrome: some View {
        projectBoardNavigationShell
            .onReceive(NotificationCenter.default.publisher(for: .suisuiOpenBoardSettings)) { _ in
                navigateWithinScene(to: .settings)
            }
            .onReceive(NotificationCenter.default.publisher(for: .suisuiOpenBoardVoiceCommand)) { _ in
                openVoiceCommandFromBoardContext()
            }
            .sheet(isPresented: $isCompactInspectorSheetPresented, onDismiss: {
                // A user-dismissed compact sheet must clear the persisted intent.
                // During a compact-to-wide resize, the width is already wide and
                // the same intent is preserved for the native inspector instead.
                if usesCompactInspectorPresentation {
                    dismissInspector()
                }
            }) {
                NavigationStack {
                    inspectorContent
                        .frame(minWidth: 360, minHeight: 480)
                }
                .onChange(of: inspectorSelectionContext) { previousSelection, selection in
                    if isCompactInspectorSheetPresented,
                       selection == .none || (previousSelection == .task && selection != .task) {
                        // Deleting a selected task otherwise swaps the modal to
                        // its parent project, while deleting a project leaves an
                        // EmptyView. Close either compact flow so the user returns
                        // to the board action they just completed.
                        dismissInspector()
                    }
                }
            }
            .navigationTitle("Suisui")
            // The Edit-menu board undo command targets the key Project Board
            // window through this focused scene value; text-field undo keeps the
            // standard responder-chain Undo item.
            .focusedSceneValue(\.projectBoardUndo, ProjectBoardUndoCommandAction(viewModel: viewModel))
            .focusedSceneValue(\.projectBoardWindow, projectBoardWindowCommandActions)
            .toolbar {
                ProjectBoardToolbarContent(
                    context: projectBoardToolbarContext,
                    route: currentBoardRoute,
                    backTitle: trail.destination(from: currentBoardRoute).map(title(of:)),
                    showsNames: projectBoardWindowWidth >= Self.toolbarNamesMinimumWidth,
                    inboxCount: viewModel.derivedReadModels.sidebarMetrics.inboxCount,
                    needsAttentionCount: viewModel.assistantQueueSnapshot.needsAttentionCount,
                    undoFeedback: viewModel.boardUndoFeedback,
                    isInspectorPresented: isInspectorEffectivelyPresented,
                    canSyncGoogleCalendar: viewModel.canSyncGoogleCalendar,
                    googleCalendarSyncHelp: viewModel.googleCalendarSyncHelp,
                    onBack: goBack,
                    onOpen: { navigateWithinScene(to: $0) },
                    onOpenSearch: { isCommandPaletteVisible = true },
                    onToggleInspector: toggleInspectorPresentation,
                    onExportTasks: beginTaskInteropExport,
                    onImportTasks: { isImportingTaskInterop = true },
                    onRequestGoogleCalendarSync: { isGoogleCalendarSyncApprovalPresented = true },
                    onReviewTaskAutomation: reviewTaskAutomation,
                    onToggleTerminal: { isTerminalPanelPresented.toggle() }
                )
            }
            .background(
                ProjectBoardWindowBridge(onWindowWidthChanged: updateProjectBoardWindowWidth)
            )
    }

    private var commandPaletteProjects: [(id: Int64, title: String, isArchived: Bool)] {
        userProjects.map { project in
            (id: project.id, title: project.title, isArchived: project.isArchived)
        }
    }

    private var commandPaletteSmartLists: [(id: String, name: String)] {
        allSmartLists.map { smartList in
            (id: smartList.id, name: smartList.isPreset ? localizedDisplay(smartList.name) : smartList.name)
        }
    }

    /// Typed scene state is the rendering source of truth. The legacy
    /// destination remains only as a compatibility facade for commands and
    /// feature bridges that have not migrated to `BoardRoute` yet.
    private var currentBoardRouteResolution: ProjectBoardRouteResolution {
        if let transientBoardRoute {
            return ProjectBoardRouteResolution(
                route: validatedRoute(transientBoardRoute),
                focus: nil
            )
        }
        let availableProjectIDs = Set(viewModel.snapshot.projects.map(\.id))
        if let override = ProjectBoardSelectionPersistence.environmentOverrideRawValue {
            let resolution = ProjectBoardRouteCodec.resolution(
                from: override,
                availableProjectIDs: availableProjectIDs
            )
            return ProjectBoardRouteResolution(
                route: validatedRoute(resolution.route),
                focus: resolution.focus
            )
        }
        if !currentSceneRouteRawValue.isEmpty {
            let resolution = ProjectBoardRouteCodec.resolution(
                from: currentSceneRouteRawValue,
                availableProjectIDs: availableProjectIDs
            )
            return ProjectBoardRouteResolution(
                route: validatedRoute(resolution.route),
                focus: resolution.focus
            )
        }
        let resolution = ProjectBoardScenePersistence.restoredResolution(
                sceneRawValue: currentSceneRouteRawValue,
                initialRawValue: initialRouteRawValue,
                availableProjectIDs: availableProjectIDs
            )
        return ProjectBoardRouteResolution(
            route: validatedRoute(resolution.route),
            focus: resolution.focus
        )
    }

    private var currentBoardRoute: BoardRoute {
        currentBoardRouteResolution.route
    }

    /// Below this the toolbar keeps its symbols and the three places, and drops
    /// the words around them.
    private static let toolbarNamesMinimumWidth: CGFloat = 860

    private func goBack() {
        guard let destination = trail.destination(from: currentBoardRoute) else { return }
        navigateWithinScene(to: destination)
    }

    private func title(of route: BoardRoute) -> String {
        if let place = ProjectBoardPlace.allCases.first(where: { $0.route == route }) {
            return localizedDisplay(place.title)
        }
        if let screen = ProjectBoardDeepScreen.allCases.first(where: { $0.route == route }) {
            return localizedDisplay(screen.title)
        }
        switch route {
        case .project(let projectID):
            return viewModel.snapshot.projects.first { $0.id == projectID }?.title
                ?? localizedDisplay(ProjectBoardPlace.projects.title)
        case .smartList(let smartListID):
            return commandPaletteSmartLists.first { $0.id == smartListID }?.name
                ?? localizedDisplay(ProjectBoardPlace.projects.title)
        case .settings:
            return localizedDisplay("Settings")
        case .primary, .review, .voiceCommand:
            return localizedDisplay(ProjectBoardPlace.today.title)
        }
    }

    private func navigateWithinScene(
        to route: BoardRoute,
        focus: BoardRouteFocus? = nil,
        updateInitialRoute: Bool = true
    ) {
        if route == .voiceCommand {
            openVoiceCommandFromBoardContext()
            return
        }
        let route = validatedRoute(route)
        if ProjectBoardSelectionPersistence.environmentOverrideRawValue == nil {
            persistRoute(route, updateInitialRoute: updateInitialRoute)
        } else {
            // Deterministic evidence overrides must remain process-local: they
            // may still exercise navigation, but never rewrite SceneStorage or
            // the next-window AppStorage preference.
            transientBoardRoute = route
        }
        if let focus {
            applyRouteFocus(focus)
        } else {
            cancelRouteFocus()
        }
        applyRouteToLegacyUI(route)
        closeConversationIfItCoversTheCanvas()
    }

    @ViewBuilder
    private var routedProjectBoardContent: some View {
        let todaySettings = appSettings().normalizedForRuntime
        switch currentBoardRoute {
        case .review(.schedule):
            ScheduleWorkflowView(viewModel: viewModel)
        case .settings:
            embeddedSettingsWorkspace
        case .primary(.today), .voiceCommand:
            TodayWorkflowView(
                viewModel: viewModel,
                selectTodayTask: selectTodayTask,
                openInspectorForTodayRailTask: openInspectorForTodayRailTask,
                openSchedule: { navigateWithinScene(to: .review(.schedule)) },
                playDailyPlanningReadout: playDailyPlanningReadoutFromSettings,
                dashboardDisplayName: todaySettings.profileDisplayName ?? "",
                dashboardDailyCapacityMinutes: todaySettings.dailyWorkCapacityMinutes,
                initiallyExpandsCatchUp: activeBoardRouteFocus == .catchUp
                    || currentBoardRouteResolution.focus == .catchUp,
                catchUpFocusRevision: catchUpFocusRevision > consumedCatchUpFocusRevision
                    ? catchUpFocusRevision
                    : nil,
                onCatchUpFocusConsumed: { revision in
                    guard activeBoardRouteFocus == .catchUp,
                          catchUpFocusRevision == revision else {
                        return false
                    }
                    consumedCatchUpFocusRevision = revision
                    activeBoardRouteFocus = nil
                    return true
                }
            )
        case .primary(.inbox):
            InboxWorkflowView(
                viewModel: viewModel,
                selectInboxTask: selectInboxTask
            )
        case .primary(.projects), .project:
            projectsHubContent
        case .smartList(let smartListID):
            if let smartList = allSmartLists.first(where: { $0.id == smartListID }) {
                SmartListWorkflowView(
                    smartList: smartList,
                    viewModel: viewModel,
                    timeZoneIdentifier: appSettings().timeZoneIdentifier,
                    onOpenTaskInspector: openTaskInspector
                )
            } else {
                ContentUnavailableView("Smart List Not Found", systemImage: "line.3.horizontal.decrease.circle")
            }
        case .review(.completed):
            DoneWorkflowView(viewModel: viewModel, appSettings: appSettings())
        case .review(.automationActivity):
            ProjectWorkflowAutomationActivityView(viewModel: viewModel, appSettings: appSettings())
        case .review(.assistantQueue), .primary(.review):
            AssistantQueueWorkflowView(viewModel: viewModel, onOpenAutomationActivity: {
                navigateWithinScene(to: .review(.automationActivity))
            })
        }
    }

    @ViewBuilder
    private var projectsHubContent: some View {
        switch currentBoardRoute {
        case .primary(.projects):
            ProjectsPortfolioOverview(
                viewModel: viewModel,
                smartLists: allSmartLists,
                onOpenProject: { projectID in
                    if viewModel.openProjectFromPortfolioCard(projectID: projectID) {
                        navigateWithinScene(to: .project(projectID))
                    }
                },
                onOpenArchivedProject: { navigateWithinScene(to: .project($0)) },
                onCreateProject: createAndOpenProject,
                onOpenSmartList: selectSmartList,
                onCreateSmartList: { isPresentingSmartListEditor = true },
                onDeleteSmartList: requestSmartListDeletion
            )
        case .project(let projectID):
            if let project = viewModel.snapshot.projects.first(where: { $0.id == projectID }) {
                ProjectBoardDetail(
                    project: project,
                    displayMode: $displayMode,
                    viewModel: viewModel,
                    onOpenProjectInspector: openProjectInspector,
                    onOpenTaskInspector: openTaskInspector
                )
            } else if viewModel.isEmptyProjectStateVisible {
                ContentUnavailableView("No Projects", systemImage: "folder")
            } else {
                ContentUnavailableView("Project Not Found", systemImage: "folder.badge.questionmark")
            }
        case .primary, .smartList, .review, .settings, .voiceCommand:
            EmptyView()
        }
    }

    private var embeddedSettingsWorkspace: some View {
        SuisuiSettingsWorkspace(
            settingsViewModel: settingsViewModel,
            shortcutSettingsViewModel: shortcutSettingsViewModel,
            appearancePreference: $appearancePreference,
            languagePreference: $languagePreference
        )
    }

    /// The conversation knows what is selected, so "move this to Friday" works
    /// without naming the task.
    private func openVoiceCommandFromBoardContext() {
        storeVoiceConversationScopeFromBoardContext()
        // One companion at a time: details and conversation never share the window.
        if isInspectorEffectivelyPresented {
            dismissInspector()
        }
        isConversationPresented = true
        NotificationCenter.default.post(
            name: .suisuiVoiceConversationScopeRequested,
            object: nil
        )
    }

    private func askInConversation(_ request: String) {
        secretaryHandoff = SecretaryHandoff(text: request, sendsImmediately: true)
        openVoiceCommandFromBoardContext()
    }

    private var secretaryReplyActions: SecretaryReplyActions {
        SecretaryReplyActions(
            openToday: { navigateWithinScene(to: .primary(.today)) },
            openInbox: { navigateWithinScene(to: .primary(.inbox)) },
            openSettings: { navigateWithinScene(to: .settings) },
            addToInbox: addToInboxKeepingSelection,
            task: { id in
                viewModel.snapshot.projects.lazy.flatMap(\.tasks).first { $0.id == id }
            },
            openTask: openInspectorForTodayRailTask
        )
    }

    /// A note made from the conversation must not swap the work open beside it.
    private func addToInboxKeepingSelection(_ text: String) -> Bool {
        let projectID = viewModel.selectedProjectID
        let taskID = viewModel.selectedTaskID
        guard viewModel.createInboxTask(InboxTaskDraft(title: text)) != nil else { return false }
        viewModel.selectedProjectID = projectID
        viewModel.selectedTaskID = taskID
        return true
    }

    /// A conversation is tied to the AI it started with. Settings may have
    /// changed that, so leaving them rebuilds it around the same exchanges,
    /// unless it is in the middle of something.
    private func refreshConversationAfterSettings() {
        guard let previous = conversation, previous.canBeRebuilt else { return }
        let next = AppRuntimeFactory.makeVoiceCaptureViewModel()
        next.continueConversation(of: previous)
        conversation = next
    }

    private func closeConversation() {
        isConversationPresented = false
    }

    private func closeConversationIfItCoversTheCanvas() {
        if conversationCoversCanvas {
            closeConversation()
        }
    }

    private func storeVoiceConversationScopeFromBoardContext() {
        let task = viewModel.selectedTask
        // The board always has some project selected behind the scenes. It is
        // what the person is talking about only while its page is open.
        let openProjectID: Int64? = if case .project(let id) = currentBoardRoute { id } else { nil }
        let projectID = task?.projectID ?? openProjectID
        let project = viewModel.snapshot.projects.first { $0.id == projectID }
        SuisuiVoiceConversationScopeBridge.store(
            .init(
                projectID: projectID,
                projectName: project?.title,
                taskID: task?.id,
                taskName: task?.title
            )
        )
    }

    /// The conversation has its own field and Settings has nothing to add, so
    /// the shared field stays away from both.
    private var composerPlace: SuisuiComposer.Place? {
        if case .fatal = viewModel.errorPresentation { return nil }
        if isConversationPresented { return nil }
        switch currentBoardRoute {
        case .settings, .voiceCommand:
            return nil
        case .primary(.today):
            return .today
        case .primary(.inbox):
            return .inbox
        case .project(let projectID):
            guard let project = viewModel.snapshot.projects.first(where: { $0.id == projectID }),
                  !project.isArchived else {
                return .other
            }
            return .project(id: project.id, title: project.title)
        case .primary, .smartList, .review:
            return .other
        }
    }

    /// Smart lists and the review queue are one column at every width; the
    /// completed page has a supporting column.
    private var composerSpansRail: Bool {
        switch currentBoardRoute {
        case .review(.completed), .review(.schedule), .review(.automationActivity): true
        case .smartList, .review: false
        case .primary, .project, .settings, .voiceCommand: true
        }
    }

    /// ⌘N always ends with the cursor in the shared field. Screens without the
    /// field hand over to the Inbox, where an unsorted task belongs anyway.
    private func composeTaskFromMenu() {
        closeConversation()
        if composerPlace == nil {
            navigateWithinScene(to: .primary(.inbox))
        }
        composer.compose()
    }

    private func createAndOpenProject() {
        guard let project = viewModel.createProject() else {
            return
        }
        navigateWithinScene(to: .project(project.id))
    }

    private func executeCommandPaletteAction(_ kind: CommandPaletteActionKind) {
        switch kind {
        case .createInboxTask(let draft):
            viewModel.createInboxTask(draft)
            navigateWithinScene(to: .primary(.inbox))
        case .openDestination(let destination):
            if destination == .catchUp {
                navigateWithinScene(to: .primary(.today), focus: .catchUp)
            } else {
                navigateWithinScene(to: typedRoute(for: destination))
            }
        case .openProject(let projectID, _):
            navigateWithinScene(to: .project(projectID))
        case .openSmartList(let smartListID, _):
            if let smartList = allSmartLists.first(where: { $0.id == smartListID }) {
                selectSmartList(smartList)
            }
        case .openVoiceCommandWindow:
            openVoiceCommandFromBoardContext()
        case .openSettingsWindow:
            navigateWithinScene(to: .settings)
        case .revealTask(let taskID, let projectID, _):
            revealTaskFromCommandPalette(taskID: taskID, projectID: projectID)
        case .openKnowledgeFrame(let id, let name, let content):
            knowledgePreview = KnowledgeFramePreview(id: id, name: name, content: content)
        }
        isCommandPaletteVisible = false
    }

    /// Switches to the destination that owns the task (its project, or Inbox
    /// for unfiled tasks) and defers the actual selection until
    /// applySelectedDestination has run, because that handler clears
    /// `selectedTaskID` on every destination change.
    private func revealTaskFromCommandPalette(taskID: Int64, projectID: Int64?) {
        let target: ProjectBoardSidebarDestination = projectID.map { .project($0) } ?? .inbox
        pendingCommandPaletteRevealTaskID = taskID
        if selectedDestination == target {
            // onChange(of: selectedDestination) will not fire again.
            applyPendingCommandPaletteRevealIfNeeded()
        } else {
            selectedDestination = target
        }
    }

    private func applyPendingCommandPaletteRevealIfNeeded() {
        guard let taskID = pendingCommandPaletteRevealTaskID else {
            return
        }
        pendingCommandPaletteRevealTaskID = nil
        if case .project(let projectID) = selectedDestination {
            viewModel.selectedProjectID = projectID
        }
        viewModel.selectedTaskID = taskID
    }

    private var allSmartLists: [SmartList] {
        SmartList.presets + savedSmartLists
    }

    private func selectSmartList(_ smartList: SmartList) {
        selectedSmartListID = smartList.id
        viewModel.selectedTaskID = nil
        allowsCompactInspectorPresentation = false
        // Smart lists overlay the detail without extending the contract-pinned
        // destination enum; clearing the destination keeps exactly one of the
        // two selection sources active at a time.
        selectedDestination = nil
        if ProjectBoardSelectionPersistence.environmentOverrideRawValue == nil {
            persistRoute(.smartList(smartList.id))
        } else {
            transientBoardRoute = .smartList(smartList.id)
        }
        closeConversationIfItCoversTheCanvas()
    }

    private func reloadSavedSmartLists() {
        savedSmartLists = (try? smartListStore?.list()) ?? []
    }

    private func saveSmartList(_ smartList: SmartList) {
        try? smartListStore?.save(smartList)
        reloadSavedSmartLists()
        if savedSmartLists.contains(where: { $0.id == smartList.id }) || SmartList.presets.contains(where: { $0.id == smartList.id }) {
            selectSmartList(smartList)
        }
    }

    private func requestSmartListDeletion(_ smartList: SmartList) {
        guard !smartList.isPreset else {
            return
        }
        pendingSmartListDeletion = smartList
    }

    private func deleteSmartList(_ smartList: SmartList) {
        guard !smartList.isPreset else {
            return
        }
        try? smartListStore?.delete(id: smartList.id)
        reloadSavedSmartLists()
        if selectedSmartListID == smartList.id {
            selectedSmartListID = nil
            selectedDestination = .today
        }
    }

    private var isInspectorEffectivelyPresented: Bool {
        InspectorPresentationPolicy.shouldPresent(
            windowWidth: Double(projectBoardWindowWidth),
            route: currentBoardRoute,
            selection: inspectorSelectionContext,
            userRequested: userRequestedInspector,
            allowsCompactPresentation: allowsCompactInspectorPresentation
        )
    }

    private var usesCompactInspectorPresentation: Bool {
        projectBoardWindowWidth < InspectorPresentationPolicy.wideMinimumWidth
    }

    /// The window width is authoritative for every desk; a desk measured during
    /// its first layout pass can report less than it gets. The side panels take
    /// their share out of the same window.
    private var cockpitAuthoritativeContentWidth: Double? {
        guard projectBoardWindowWidth > 0 else {
            return nil
        }
        let windowWidth = Double(projectBoardWindowWidth)
        if isConversationPresented, !conversationCoversCanvas {
            return windowWidth - CockpitLayoutPolicy.conversationWidth
        }
        guard isInspectorEffectivelyPresented, !usesCompactInspectorPresentation else {
            return windowWidth
        }
        let besideInspector = windowWidth - Self.inspectorIdealWidth
        // Nothing is measured during the first layout pass.
        return measuredDetailWidth > 0 ? min(besideInspector, Double(measuredDetailWidth)) : besideInspector
    }

    private static let inspectorIdealWidth = 280.0

    private var wideInspectorBinding: Binding<Bool> {
        Binding(
            get: {
                isInspectorEffectivelyPresented
                    && !usesCompactInspectorPresentation
            },
            set: { isPresented in
                if isPresented {
                    requestInspectorPresentation()
                } else if !usesCompactInspectorPresentation {
                    // SwiftUI also writes `false` to the inactive native
                    // presenter. Only the wide presenter may clear the shared
                    // scene intent while the window is actually wide.
                    dismissInspector()
                }
            }
        )
    }

    @ViewBuilder
    private var inspectorContent: some View {
        Group {
            if let task = viewModel.selectedTask {
                TaskInspectorView(
                    task: task,
                    viewModel: viewModel,
                    onClose: dismissInspector
                )
            } else if let project = selectedProjectForInspector {
                ProjectInspectorView(
                    project: project,
                    viewModel: viewModel,
                    developmentTaskID: projectInspectorDevelopmentContext.taskID,
                    onReviewDevelopmentAutomation: presentDevelopmentAutomationReview,
                    onClose: dismissInspector
                )
            } else {
                EmptyView()
            }
        }
    }

    private var inspectorSelectionContext: InspectorSelectionContext {
        if viewModel.selectedTask != nil {
            return .task
        }
        if selectedProjectForInspector != nil {
            return .project
        }
        return .none
    }

    private func requestInspectorPresentation() {
        closeConversation()
        userRequestedInspector = true
        persistPrimaryPresentationStateIfNeeded()
        allowsCompactInspectorPresentation = true
        if usesCompactInspectorPresentation {
            // Drive the compact sheet with dedicated state. A computed binding
            // can be reset by SwiftUI while its sibling inspector presenter is
            // inactive, making an explicit Edit action appear to do nothing.
            isCompactInspectorSheetPresented = true
        }
    }

    private func openProjectInspector() {
        // Project and task details are mutually exclusive inspector surfaces,
        // but development automation still needs the task the user was acting
        // on. Preserve only that context before changing the rendered surface.
        projectInspectorDevelopmentContext.handle(
            .openProject(taskID: viewModel.selectedTaskID)
        )
        viewModel.selectedTaskID = nil
        requestInspectorPresentation()
    }

    private func openTaskInspector(_ taskID: Int64) {
        projectInspectorDevelopmentContext.handle(.openTaskInspector)
        viewModel.selectedTaskID = taskID
        requestInspectorPresentation()
    }

    private func updateProjectBoardWindowWidth(_ width: CGFloat) {
        let intent = InspectorPresentationPolicy.intentAfterResize(
            previousWindowWidth: Double(projectBoardWindowWidth),
            currentWindowWidth: Double(width),
            intent: InspectorPresentationIntent(
                userRequested: userRequestedInspector,
                allowsCompactPresentation: allowsCompactInspectorPresentation
            )
        )
        projectBoardWindowWidth = width
        userRequestedInspector = intent.userRequested
        persistPrimaryPresentationStateIfNeeded()
        allowsCompactInspectorPresentation = intent.allowsCompactPresentation
        if usesCompactInspectorPresentation {
            isCompactInspectorSheetPresented = isInspectorEffectivelyPresented
        } else {
            isCompactInspectorSheetPresented = false
        }
    }

    private func dismissInspector() {
        projectInspectorDevelopmentContext.handle(.dismissInspector)
        isCompactInspectorSheetPresented = false
        userRequestedInspector = false
        persistPrimaryPresentationStateIfNeeded()
        allowsCompactInspectorPresentation = false
    }

    private func presentDevelopmentAutomationReview(_ plan: ActionPlan) {
        developmentAutomationReviewSheet = DevelopmentAutomationReviewSheet(
            id: plan.id,
            viewModel: developmentAutomationReviewSession(plan)
        )
    }

    private func restorePrimaryPresentationStateIfNeeded() {
        guard restoresPrimaryPresentationState,
              !isPresentationPersistenceDisabled else { return }
        // SceneStorage keeps simultaneous windows isolated. OS window
        // restoration is deliberately disabled, so a primary-only copy carries
        // safe presentation preferences across a completely fresh launch.
        userRequestedInspector = primaryUserRequestedInspector
    }

    private func persistPrimaryPresentationStateIfNeeded() {
        guard restoresPrimaryPresentationState,
              !isPresentationPersistenceDisabled else { return }
        primaryUserRequestedInspector = userRequestedInspector
    }

    private var isPresentationPersistenceDisabled: Bool {
        // Evidence launches must not inherit or overwrite the developer's
        // real inspector preference through AppStorage.
        ProcessInfo.processInfo.environment[
            "SUISUI_DISABLE_PROJECT_BOARD_PRESENTATION_PERSISTENCE"
        ] == "1"
    }

    private var selectedProjectForInspector: ProjectBoardProject? {
        guard case .project(let projectID) = selectedDestination else {
            return nil
        }
        return viewModel.snapshot.projects.first { $0.id == projectID }
    }

    private var userProjects: [ProjectBoardProject] {
        viewModel.snapshot.projects.filter { $0.id != viewModel.inboxProject?.id }
    }

    private var isDeveloperModeEnabled: Bool {
        appSettings().isDeveloperModeEnabled
    }

    private var projectBoardToolbarContext: ProjectBoardToolbarContext {
        ProjectBoardToolbarContext(
            routeKind: projectBoardToolbarRouteKind,
            isDeveloperModeEnabled: isDeveloperModeEnabled,
            hasInspectorSelection: inspectorSelectionContext != .none
        )
    }

    private var projectBoardToolbarRouteKind: ProjectBoardToolbarContext.RouteKind {
        switch currentBoardRoute {
        case .primary(.today):
            .today
        case .primary(.inbox):
            .inbox
        case .primary(.projects):
            .projects
        case .primary(.review), .review:
            .review
        case .project:
            .project
        case .smartList:
            .smartList
        case .settings:
            .settings
        case .voiceCommand:
            .today
        }
    }

    private var projectBoardWindowCommandActions: ProjectBoardWindowCommandActions {
        ProjectBoardWindowCommandActions(
            viewModelID: ObjectIdentifier(viewModel),
            context: projectBoardToolbarContext,
            isConversationPresented: isConversationPresented,
            isInspectorPresented: isInspectorEffectivelyPresented,
            isTerminalPresented: isTerminalPanelPresented,
            canSyncGoogleCalendar: viewModel.canSyncGoogleCalendar,
            importTasks: { isImportingTaskInterop = true },
            exportTasks: beginTaskInteropExport,
            requestGoogleCalendarSync: { isGoogleCalendarSyncApprovalPresented = true },
            reviewTaskAutomation: reviewTaskAutomation
        )
    }

    private func reviewTaskAutomation() {
        // Preparing the deterministic review decision does not
        // consume LLM budget; reveal the selected task inspector
        // so the action always lands on reviewable output.
        let decision = viewModel.prepareTaskAutomationReview(settings: taskAutomationSettings())
        if decision.status == .readyForReview,
           let taskID = decision.selectedTasks.first?.id {
            openTaskInspector(taskID)
        }
    }

    private func toggleInspectorPresentation() {
        if isInspectorEffectivelyPresented {
            dismissInspector()
        } else {
            requestInspectorPresentation()
        }
    }

    private var terminalWorkingDirectory: URL {
        if let workspacePath = appSettings().defaultWorkspacePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           workspacePath.hasPrefix("/") {
            return URL(fileURLWithPath: workspacePath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    private func restoreSelectedDestinationIfNeeded() {
        // A smart list selection intentionally leaves the destination nil, so a
        // data-change reload must not clobber it by restoring the persisted
        // destination underneath the visible smart list.
        guard selectedSmartListID == nil else {
            return
        }
        if VoiceEvidenceLaunch.shouldOpenOnLaunch {
            if transientBoardRoute == nil {
                isConversationPresented = true
            }
            let route = validatedRoute(transientBoardRoute ?? .voiceCommand)
            transientBoardRoute = route
            applyRouteToLegacyUI(route)
            applySelectedTaskOverrideIfNeeded()
            return
        }
        if SettingsEvidenceLaunch.shouldOpenOnLaunch {
            let route = BoardRoute.settings
            transientBoardRoute = route
            applyRouteToLegacyUI(route)
            applySelectedTaskOverrideIfNeeded()
            return
        }
        if ProjectBoardSelectionPersistence.environmentOverrideRawValue != nil,
           let transientBoardRoute {
            // Evidence launches may navigate within the same owned process.
            // Data-change notifications reload the board, but must not reset a
            // currently visible typed route back to the launch override.
            let route = validatedRoute(transientBoardRoute)
            self.transientBoardRoute = route
            applyRouteToLegacyUI(route)
            applySelectedTaskOverrideIfNeeded()
            return
        }
        let availableProjectIDs = Set(viewModel.snapshot.projects.map(\.id))
        let resolution: ProjectBoardRouteResolution
        if let override = ProjectBoardSelectionPersistence.environmentOverrideRawValue {
            resolution = ProjectBoardRouteCodec.resolution(
                from: override,
                availableProjectIDs: availableProjectIDs
            )
            if resolution.route == .voiceCommand {
                isConversationPresented = true
            }
            let route = validatedRoute(resolution.route)
            transientBoardRoute = route
            applyRouteFocus(resolution.focus)
            applyRouteToLegacyUI(route)
            applySelectedTaskOverrideIfNeeded()
            return
        } else {
            resolution = ProjectBoardScenePersistence.restoredResolution(
                sceneRawValue: currentSceneRouteRawValue,
                initialRawValue: initialRouteRawValue,
                availableProjectIDs: availableProjectIDs
            )
        }
        if resolution.route == .voiceCommand {
            // Older windows could be saved with the conversation as their screen.
            isConversationPresented = true
        }
        let validatedRoute = validatedRoute(resolution.route)
        applyRouteFocus(resolution.focus)
        persistRoute(validatedRoute, updateInitialRoute: false)
        applyRouteToLegacyUI(validatedRoute)
        applySelectedTaskOverrideIfNeeded()
    }

    private func applyRouteFocus(_ focus: BoardRouteFocus?) {
        guard focus == .catchUp else {
            return
        }
        // The revision is view-local state, so a migrated deep link can expand
        // Catch Up exactly once without leaking presentation state to another
        // Project Board window.
        activeBoardRouteFocus = focus
        catchUpFocusRevision += 1
    }

    private func cancelRouteFocus() {
        activeBoardRouteFocus = nil
        consumedCatchUpFocusRevision = catchUpFocusRevision
    }

    private func persistSelectedDestination(_ destination: ProjectBoardSidebarDestination?) {
        guard ProjectBoardSelectionPersistence.environmentOverrideRawValue == nil else {
            return
        }
        guard let destination else {
            return
        }
        persistRoute(typedRoute(for: destination))
    }

    private func persistRoute(_ route: BoardRoute, updateInitialRoute: Bool = true) {
        guard ProjectBoardSelectionPersistence.environmentOverrideRawValue == nil else {
            return
        }
        let rawValue = ProjectBoardRouteCodec.rawValue(for: route)
        currentSceneRouteRawValue = rawValue
        if updateInitialRoute, ProjectBoardScenePersistence.seedsNewWindows(route) {
            // This preference seeds only future windows. Existing windows never
            // restore from it once their own SceneStorage route is present.
            initialRouteRawValue = rawValue
        }
    }

    private func typedRoute(for destination: ProjectBoardSidebarDestination) -> BoardRoute {
        switch destination {
        case .inbox:
            .primary(.inbox)
        case .assistantQueue:
            .review(.assistantQueue)
        case .today, .catchUp:
            .primary(.today)
        case .schedule:
            .review(.schedule)
        case .done:
            .review(.completed)
        case .projects:
            .primary(.projects)
        case .project(let projectID):
            .project(projectID)
        }
    }

    private func validatedRoute(_ route: BoardRoute) -> BoardRoute {
        switch route {
        case .primary(.review):
            return .review(.assistantQueue)
        case .project(let projectID):
            return viewModel.snapshot.projects.contains(where: { $0.id == projectID })
                ? route
                : .primary(.today)
        case .smartList(let smartListID):
            return allSmartLists.contains(where: { $0.id == smartListID })
                ? route
                : .primary(.today)
        case .voiceCommand:
            // The conversation opens beside a screen; it is not one.
            return .primary(.today)
        case .primary, .review, .settings:
            return route
        }
    }

    private func applyRouteToLegacyUI(_ route: BoardRoute) {
        let destination: ProjectBoardSidebarDestination?
        let smartListID: String?
        switch route {
        case .primary(.today):
            destination = .today
            smartListID = nil
        case .primary(.inbox):
            destination = .inbox
            smartListID = nil
        case .primary(.projects):
            destination = .projects
            smartListID = nil
        case .primary(.review):
            // The compatibility facade has no Review overview case. Assistant
            // Queue preserves the legacy non-project selection semantics while
            // the typed route remains the rendering source of truth.
            destination = .assistantQueue
            smartListID = nil
        case .project(let projectID):
            destination = .project(projectID)
            smartListID = nil
        case .smartList(let routeSmartListID):
            destination = nil
            smartListID = routeSmartListID
        case .review(.schedule):
            destination = .schedule
            smartListID = nil
        case .review(.completed):
            destination = .done
            smartListID = nil
        case .review(.automationActivity), .review(.assistantQueue):
            destination = .assistantQueue
            smartListID = nil
        case .settings, .voiceCommand:
            destination = nil
            smartListID = nil
        }
        selectedSmartListID = smartListID
        applyLegacyDestinationWithinScene(destination)
    }

    private func applyLegacyDestinationWithinScene(
        _ destination: ProjectBoardSidebarDestination?
    ) {
        let previousDestination = selectedDestination
        if previousDestination != destination {
            // SwiftUI invokes onChange after this mutation. Keep suppression
            // pending until that callback consumes it; resetting here would
            // let targeted payload routing overwrite the new-window default.
            pendingDestinationPersistenceSuppression = ProjectBoardDestinationPersistenceSuppression(
                destination: destination
            )
            selectedDestination = destination
        }
        applySelectedDestination(
            destination,
            previousDestination: previousDestination
        )
    }

    private func consumePendingSceneOpenRequests() {
        while let request = sceneCoordinator.consumeNext(for: sceneID) {
            applySceneOpenRequest(request)
        }
    }

    private func applySceneOpenRequest(_ request: ProjectBoardOpenRequest) {
        if request.route == .voiceCommand {
            openVoiceCommandFromBoardContext()
            consumeSecretaryFirstCaptureIfNeeded(id: request.id)
            sceneCoordinator.acknowledgeApplied(requestID: request.id)
            return
        }
        let route = validatedRoute(request.route)
        let previousDestination = selectedDestination
        let review = TaskReviewNavigation.pending.consume(id: request.id)
        if ProjectBoardSelectionPersistence.environmentOverrideRawValue == nil {
            persistRoute(
                route,
                updateInitialRoute: ProjectBoardScenePersistence.shouldUpdateInitialRoute(for: request)
            )
        } else {
            transientBoardRoute = route
        }
        applyRouteToLegacyUI(route)
        closeConversationIfItCoversTheCanvas()

        // Payload bridges retain only feature-specific data. Navigation and ID
        // ownership are consumed once here by the shared scene coordinator.
        switch route {
        case .primary(.inbox):
            consumePendingVoiceInboxTriageRequestIfNeeded(id: request.id)
        case .primary(.today):
            consumePendingVoiceDailyPlanningReviewRequestIfNeeded(id: request.id)
        case .review(.assistantQueue):
            consumePendingVoiceDailyPlanningReviewRequestIfNeeded(id: request.id)
            consumePendingAssistantQueueRequestIfNeeded(id: request.id)
        case .project(let projectID):
            if let review, review.projectID == projectID,
               viewModel.snapshot.projects.first(where: { $0.id == projectID })?.tasks.contains(where: { $0.id == review.taskID }) == true {
                // A destination change clears selectedTaskID during onChange.
                if previousDestination == selectedDestination { openTaskInspector(review.taskID) }
                else { pendingReviewTarget = review }
            }
        case .primary, .smartList, .review, .settings, .voiceCommand:
            break
        }
        // Acknowledge only after route state and any feature payload are
        // applied. Follow-up focus work can now wait on this exact request ID.
        sceneCoordinator.acknowledgeApplied(requestID: request.id)
    }

    private func applySelectedDestination(
        _ destination: ProjectBoardSidebarDestination?,
        previousDestination: ProjectBoardSidebarDestination?
    ) {
        // Data reloads may reapply the same scene destination. Only real
        // navigation invalidates the task context shown in the inspector.
        if previousDestination != destination {
            projectInspectorDevelopmentContext.handle(.destinationChanged)
        }
        switch destination {
        case .project(let projectID):
            viewModel.selectedProjectID = projectID
            viewModel.selectedTaskID = nil
        case .inbox, .assistantQueue, .today, .catchUp, .schedule, .done, .projects, .none:
            viewModel.selectedTaskID = nil
        }
    }

    private func consumePendingVoiceDailyPlanningReviewRequestIfNeeded(id: UUID) {
        guard let request = SuisuiVoiceDailyPlanningReviewBridge.consumePendingRequest(id: id) else {
            return
        }
        handleVoiceDailyPlanningReviewRequest(
            sourceTranscript: normalizedVoiceDailyPlanningReviewTranscript(request.sourceTranscript),
            actionDraftKind: request.actionDraftKind
        )
    }

    private func consumePendingVoiceInboxTriageRequestIfNeeded(id: UUID) {
        guard let request = SuisuiVoiceInboxTriageBridge.consumePendingRequest(id: id) else {
            return
        }
        handleVoiceInboxTriageRequest(request: request)
    }

    private func consumeSecretaryFirstCaptureIfNeeded(id: UUID) {
        guard let capture = SecretaryConversationSeed.shared.take(requestID: id) else {
            return
        }
        secretaryHandoff = SecretaryHandoff(text: capture, sendsImmediately: false)
    }

    private func consumePendingAssistantQueueRequestIfNeeded(id: UUID) {
        guard let request = SuisuiAssistantQueueBridge.consumePendingOpen(id: id) else {
            return
        }
        handleAssistantQueueOpenRequest(request: request)
    }

    private func handleVoiceDailyPlanningReviewRequest(_ notification: Notification) {
        guard let request = notification.userInfo?[SuisuiVoiceDailyPlanningReviewBridge.requestUserInfoKey]
            as? SuisuiVoiceDailyPlanningReviewBridge.Request,
              let openRequest = sceneCoordinator.consume(requestID: request.id, for: sceneID) else {
            return
        }
        applySceneOpenRequest(openRequest)
    }

    private func normalizedVoiceDailyPlanningReviewTranscript(_ transcript: String) -> String {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Today daily planning review") : trimmed
    }

    private func handleVoiceDailyPlanningReviewRequest(
        sourceTranscript: String,
        actionDraftKind: DailyPlanningActionDraftKind? = nil
    ) {
        viewModel.load()
        _ = viewModel.prepareDailyPlanningReview(transcript: sourceTranscript)
        let summary = viewModel.derivedReadModels.missedTaskReview
        if let actionDraftKind {
            // Voice-triggered planning actions still become Assistant Queue
            // drafts so Today review can suggest writes without mutating tasks
            // before explicit user approval.
            let queued = viewModel.enqueueDailyPlanningActionDraft(
                kind: actionDraftKind,
                transcript: sourceTranscript
            )
            if queued {
                navigateWithinScene(
                    to: .review(.assistantQueue),
                    updateInitialRoute: false
                )
            } else {
                navigateToTodayForDailyPlanning(summary: summary)
            }
        } else {
            navigateToTodayForDailyPlanning(summary: summary)
        }
        playDailyPlanningReadoutFromSettings()
    }

    private func navigateToTodayForDailyPlanning(summary: MissedTaskReviewSummary) {
        navigateWithinScene(
            to: .primary(.today),
            focus: summary.newlyMissedCount > 0 ? .catchUp : nil,
            updateInitialRoute: false
        )
    }

    private func playDailyPlanningReadoutFromSettings() {
        Task {
            let settings = appSettings().normalizedForRuntime
            _ = await viewModel.playDailyPlanningReviewReadout(
                using: AppTextToSpeechRuntimeFactory.makePreviewer(
                    settings: settings,
                    temporaryDirectoryPrefix: "suisui-daily-planning-readout",
                    outputFilename: "readout.wav"
                ),
                languageCode: settings.ttsLanguageCode,
                voiceID: settings.selectedTTSVoiceID,
                provider: settings.ttsProvider
            )
        }
    }

    private func handleVoiceInboxTriageRequest(_ notification: Notification) {
        guard let request = notification.userInfo?[SuisuiVoiceInboxTriageBridge.requestUserInfoKey]
            as? SuisuiVoiceInboxTriageBridge.Request,
              let openRequest = sceneCoordinator.consume(requestID: request.id, for: sceneID) else {
            return
        }
        applySceneOpenRequest(openRequest)
    }

    private func handleVoiceInboxTriageRequest(request: SuisuiVoiceInboxTriageBridge.Request) {
        viewModel.load()
        openInboxForVoiceTriage()
        _ = viewModel.applyInboxVoiceTriageCommand(request.command)
    }

    private func openInboxForVoiceTriage() {
        if selectedDestination != .inbox {
            applyLegacyDestinationWithinScene(.inbox)
        }
        allowsCompactInspectorPresentation = false
    }

    private func handleAssistantQueueOpenRequest(_ notification: Notification) {
        guard let request = notification.userInfo?[SuisuiAssistantQueueBridge.requestUserInfoKey]
            as? SuisuiAssistantQueueBridge.Request,
              let openRequest = sceneCoordinator.consume(requestID: request.id, for: sceneID) else {
            return
        }
        applySceneOpenRequest(openRequest)
    }

    private func handleAssistantQueueOpenRequest(request: SuisuiAssistantQueueBridge.Request) {
        viewModel.load()
        applyLegacyDestinationWithinScene(.assistantQueue)
        _ = viewModel.focusAssistantQueueExecutionHandoff(id: request.itemID)
    }

    private func applySelectedTaskOverrideIfNeeded() {
        guard let taskID = ProjectBoardTaskSelectionPersistence.environmentOverrideTaskID,
              let task = viewModel.snapshot.projects.flatMap(\.tasks).first(where: { $0.id == taskID }) else {
            return
        }
        // The override is env-only because release evidence needs deterministic
        // first selection without changing the user's persisted Project Board state.
        viewModel.selectedProjectID = task.projectID
        viewModel.selectedTaskID = task.id
        // Inbox and Today own their review details in persistent workflow rails;
        // opening the broader inspector here would hide the seeded evidence state.
        allowsCompactInspectorPresentation = false
    }

    private func selectTodayTask(_ task: ProjectBoardTask) {
        openInspectorForTodayRailTask(task.id)
    }

    private func selectInboxTask(_ task: ProjectBoardTask) {
        // Inbox triage keeps consecutive voice captures in the workflow rail so
        // users can classify them without the broader edit inspector taking focus.
        viewModel.selectedTaskID = task.id
    }

    private func openInspectorForTodayRailTask(_ taskID: Int64) {
        viewModel.selectedTaskID = taskID
        guard viewModel.selectedTask != nil else {
            return
        }

        requestInspectorPresentation()
    }

    private var taskInteropDefaultExportFilename: String {
        "suisui-tasks-\(Self.exportDateFormatter.string(from: Date())).json"
    }

    private func beginTaskInteropExport() {
        guard let data = viewModel.exportTaskInteropJSON() else {
            return
        }
        taskInteropExportDocument = TaskInteropFileDocument(data: data)
        isExportingTaskInterop = true
    }

    private func approveGoogleCalendarSync() {
        isGoogleCalendarSyncApprovalPresented = false
        _ = viewModel.syncDueTasksToGoogleCalendar(approvalToken: UUID().uuidString)
    }

    private func handleTaskInteropImport(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard let url = urls.first else {
                return
            }
            let isSecurityScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isSecurityScoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            let data = try Data(contentsOf: url)
            _ = viewModel.importTaskInteropJSON(data)
        } catch {
            viewModel.recordTaskInteropFileFailure(error)
        }
    }

    private static let exportDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
