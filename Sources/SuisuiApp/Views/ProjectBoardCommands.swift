import SuisuiCore
import SwiftUI

/// Focused-scene handle for the board-operation undo stack. Equality tracks the
/// owning view model and undo availability so SwiftUI refreshes the Edit-menu
/// item exactly when the stack flips between empty and undoable.
struct ProjectBoardUndoCommandAction: Equatable {
    let canUndo: Bool
    private let viewModelID: ObjectIdentifier
    private let perform: @MainActor () -> Void

    @MainActor
    init(viewModel: ProjectBoardViewModel) {
        canUndo = viewModel.canUndoBoardOperation
        viewModelID = ObjectIdentifier(viewModel)
        perform = { viewModel.undoLastBoardOperation() }
    }

    @MainActor
    func callAsFunction() {
        perform()
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.viewModelID == rhs.viewModelID && lhs.canUndo == rhs.canUndo
    }
}

private struct ProjectBoardUndoFocusedValueKey: FocusedValueKey {
    typealias Value = ProjectBoardUndoCommandAction
}

extension FocusedValues {
    var projectBoardUndo: ProjectBoardUndoCommandAction? {
        get { self[ProjectBoardUndoFocusedValueKey.self] }
        set { self[ProjectBoardUndoFocusedValueKey.self] = newValue }
    }
}

/// Edit-menu entry for the board-operation undo stack. The ⌘Z key itself is
/// handled by the focused Kanban container (so text fields keep the standard
/// text Undo); this command adds the discoverable menu affordance and stays
/// enabled only while the key Project Board window has an undoable operation.
struct SuisuiProjectBoardUndoCommands: Commands {
    @FocusedValue(\.projectBoardUndo) private var projectBoardUndo

    var body: some Commands {
        CommandGroup(after: .undoRedo) {
            Button {
                projectBoardUndo?()
            } label: {
                Label("Undo Board Operation", systemImage: "arrow.uturn.backward")
            }
            .disabled(projectBoardUndo?.canUndo != true)
            .help("Undo the last board task change")
            .accessibilityIdentifier("project-board-undo-command")
            .accessibilityHint("Reverts the most recent task completion, move, edit, or delete on the Project Board.")
        }
    }
}

/// Focused-scene handle for the window's toolbar and File actions. Equality
/// tracks everything the menu titles and availability depend on.
struct ProjectBoardWindowCommandActions: Equatable {
    let viewModelID: ObjectIdentifier
    let context: ProjectBoardToolbarContext
    let isConversationPresented: Bool
    let isInspectorPresented: Bool
    let isTerminalPresented: Bool
    let canSyncGoogleCalendar: Bool
    let importTasks: @MainActor () -> Void
    let exportTasks: @MainActor () -> Void
    let requestGoogleCalendarSync: @MainActor () -> Void
    let reviewTaskAutomation: @MainActor () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.viewModelID == rhs.viewModelID
            && lhs.context == rhs.context
            && lhs.isConversationPresented == rhs.isConversationPresented
            && lhs.isInspectorPresented == rhs.isInspectorPresented
            && lhs.isTerminalPresented == rhs.isTerminalPresented
            && lhs.canSyncGoogleCalendar == rhs.canSyncGoogleCalendar
    }
}

private struct ProjectBoardWindowFocusedValueKey: FocusedValueKey {
    typealias Value = ProjectBoardWindowCommandActions
}

extension FocusedValues {
    var projectBoardWindow: ProjectBoardWindowCommandActions? {
        get { self[ProjectBoardWindowFocusedValueKey.self] }
        set { self[ProjectBoardWindowFocusedValueKey.self] = newValue }
    }
}

/// Menu-bar home for every toolbar action, so features inside the More menu
/// stay discoverable. Shortcuts are declared only here.
///
/// AppKit keeps the enabled state from the last time a menu was opened, so an
/// item disabled at launch swallows its shortcut until then. Items with a
/// shortcut stay enabled and resolve the target board when pressed; the focused
/// value only supplies titles and the availability of shortcut-free items.
struct SuisuiProjectBoardWindowCommands: Commands {
    let isDeveloperModeEnabled: Bool
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.projectBoardWindow) private var window

    var body: some Commands {
        // ⌘N adds the thing people add most. The system's New Window item would
        // claim the same key, so it is restated here with its own shortcut.
        CommandGroup(replacing: .newItem) {
            Button("New Task") { request(.createTask) }
                .keyboardShortcut("n", modifiers: [.command])
            Button("New Project") { request(.createProject) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Window") { openWindow(id: "project-board") }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }

        CommandGroup(after: .importExport) {
            Button("Import Tasks") { window?.importTasks() }
                .disabled(window == nil)
            Button("Export Tasks") { window?.exportTasks() }
                .disabled(window == nil)
            Button("Google Calendar Sync") { window?.requestGoogleCalendarSync() }
                .disabled(window?.canSyncGoogleCalendar != true)
            Button("Review Task Automation") { window?.reviewTaskAutomation() }
                .disabled(window?.context.showsAutomation != true)
        }

        // `.sidebar` also holds Enter Full Screen, so add before it, never replace it.
        CommandGroup(before: .sidebar) {
            Button(window?.isConversationPresented == true ? "Close the conversation" : "Ask Suisui") {
                request(.toggleConversation)
            }
            .keyboardShortcut("j", modifiers: [.command])

            Button(window?.isInspectorPresented == true ? "Hide Details" : "Show Details") {
                request(.toggleInspector)
            }
            .keyboardShortcut("i", modifiers: [.command, .control])

            if isDeveloperModeEnabled {
                Button(window?.isTerminalPresented == true ? "Hide Terminal" : "Show Terminal") {
                    request(.toggleTerminal)
                }
                .keyboardShortcut("`", modifiers: [.control])
            }

            Divider()
        }
    }

    private func request(_ action: ProjectBoardShortcutAction) {
        ProjectBoardSceneCoordinator.shared.requestShortcutOrOpenWindow(action) {
            openWindow(id: "project-board")
        }
    }
}

extension Notification.Name {
    // .suisuiProjectBoardDidChange moved to SuisuiCore (FirstRunOnboarding.swift)
    // so core store writers can post it without duplicating the raw name.
    static let suisuiProjectBoardCommandReady = Notification.Name("dev.suisui.projectBoardCommandReady")
    static let suisuiVoiceDailyPlanningReviewRequested = Notification.Name("dev.suisui.voiceDailyPlanningReviewRequested")
    static let suisuiVoiceInboxTriageRequested = Notification.Name("dev.suisui.voiceInboxTriageRequested")
    static let suisuiAssistantQueueRequested = Notification.Name("dev.suisui.assistantQueueRequested")
    static let suisuiOpenBoardSettings = Notification.Name("dev.suisui.openBoardSettings")
    static let suisuiOpenBoardVoiceCommand = Notification.Name("dev.suisui.openBoardVoiceCommand")
}

@MainActor
enum SuisuiAssistantQueueBridge {
    struct Request: Equatable {
        var id: UUID
        var itemID: String
    }

    static let requestUserInfoKey = "request"
    private static var pendingRequests = ProjectBoardRequestPayloadStore<Request>()

    static func storePendingOpen(itemID: String?) -> Request? {
        guard let itemID = itemID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !itemID.isEmpty else {
            return nil
        }
        let request = Request(id: UUID(), itemID: itemID)
        return pendingRequests.store(request, id: request.id) ? request : nil
    }

    static func consumePendingOpen(id: UUID) -> Request? {
        pendingRequests.consume(id: id)
    }

    static func discardPendingOpen(id: UUID) {
        pendingRequests.discard(id: id)
    }
}

@MainActor
enum SuisuiVoiceDailyPlanningReviewBridge {
    struct Request: Equatable {
        var id: UUID
        var sourceTranscript: String
        var actionDraftKind: DailyPlanningActionDraftKind?
    }

    static let requestUserInfoKey = "request"
    private static var pendingRequests = ProjectBoardRequestPayloadStore<Request>()

    static func storePendingRequest(_ request: VoiceDailyPlanningReviewRequest) -> Request? {
        let bridgeRequest = Request(
            id: request.id,
            sourceTranscript: normalized(request.sourceTranscript),
            actionDraftKind: request.requestedActionDraftKind
        )
        return pendingRequests.store(bridgeRequest, id: bridgeRequest.id) ? bridgeRequest : nil
    }

    static func consumePendingRequest(id: UUID) -> Request? {
        pendingRequests.consume(id: id)
    }

    static func discardPendingRequest(id: UUID) {
        pendingRequests.discard(id: id)
    }

    private static func normalized(_ sourceTranscript: String) -> String {
        sourceTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
enum SuisuiVoiceInboxTriageBridge {
    struct Request: Equatable {
        var id: UUID
        var command: InboxVoiceTriageCommand
    }

    static let requestUserInfoKey = "request"
    private static var pendingRequests = ProjectBoardRequestPayloadStore<Request>()

    static func storePendingRequest(_ request: VoiceInboxTriageRequest) -> Request? {
        let bridgeRequest = Request(id: request.id, command: request.command)
        return pendingRequests.store(bridgeRequest, id: bridgeRequest.id) ? bridgeRequest : nil
    }

    static func consumePendingRequest(id: UUID) -> Request? {
        pendingRequests.consume(id: id)
    }

    static func discardPendingRequest(id: UUID) {
        pendingRequests.discard(id: id)
    }
}
