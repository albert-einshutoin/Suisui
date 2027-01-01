import Combine
import Foundation

private struct TodayFeatureReadState: Equatable {
    let snapshot: TodayWorkflowSnapshot
    let catchUpCount: Int
    let missedTaskReview: MissedTaskReviewSummary
    let schedule: ProjectBoardScheduleReadModel
    let projectTitlesByTaskID: [Int64: String]
}

/// A project an Inbox item can be filed under.
public struct InboxDestination: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let title: String
}

public struct TodayFeatureState: Equatable {
    public var snapshot: TodayWorkflowSnapshot
    public var catchUpCount: Int
    public var missedTaskReview: MissedTaskReviewSummary
    public var schedule: ProjectBoardScheduleReadModel
    public var projectTitlesByTaskID: [Int64: String]
    public var showsCompletedWorkflowTasks: Bool
    public var selectedTaskID: Int64?
    public var commandFeedback: String?
    public var scheduleDraft: TodayScheduleDraft?
    public var dailyPlanningReview: DailyPlanningReview?
    public var integrationStates: TodayIntegrationStates
    public var waitingApprovals: [AssistantQueueReadModelRow]
    public var unsortedInbox: [ProjectBoardTask]
    public var inboxDestinations: [InboxDestination]
    public var inboxFeedback: InboxClassificationFeedback?
    public var externalEvents: [ExternalScheduleEvent]
}

@MainActor
public final class TodayFeatureViewModel: ObservableObject {
    @Published public private(set) var state: TodayFeatureState

    public var snapshot: TodayWorkflowSnapshot { state.snapshot }
    public var catchUpCount: Int { state.catchUpCount }
    public var missedTaskReview: MissedTaskReviewSummary { state.missedTaskReview }
    public var schedule: ProjectBoardScheduleReadModel { state.schedule }
    public var projectTitlesByTaskID: [Int64: String] { state.projectTitlesByTaskID }
    public var showsCompletedWorkflowTasks: Bool { state.showsCompletedWorkflowTasks }
    public var selectedTaskID: Int64? { state.selectedTaskID }
    public var commandFeedback: String? { state.commandFeedback }
    public var scheduleDraft: TodayScheduleDraft? { state.scheduleDraft }
    public var dailyPlanningReview: DailyPlanningReview? { state.dailyPlanningReview }
    public var integrationStates: TodayIntegrationStates { state.integrationStates }
    public var waitingApprovals: [AssistantQueueReadModelRow] { state.waitingApprovals }
    public var unsortedInbox: [ProjectBoardTask] { state.unsortedInbox }
    public var inboxDestinations: [InboxDestination] { state.inboxDestinations }
    public var inboxFeedback: InboxClassificationFeedback? { state.inboxFeedback }
    public var externalEvents: [ExternalScheduleEvent] { state.externalEvents }
    public let focusSession: TodayFocusSessionStore

    private let board: ProjectBoardViewModel
    private var observations: Set<AnyCancellable> = []
    private var featureActionDepth = 0
    private var hasScheduledSynchronization = false

    public init(
        board: ProjectBoardViewModel,
        focusSessionRegistry: TodayFocusSessionStoreRegistry = .shared
    ) {
        self.board = board
        self.focusSession = focusSessionRegistry.focusSession
        self.state = Self.makeState(from: board)

        // Today subscribes only to the state it renders. Automation, receipt,
        // and MCP publications remain on the compatibility board facade, while
        // Calendar readiness is intentionally observed so Settings changes
        // refresh the read-only integration card without render-path I/O.
        board.$derivedReadModels
            .map { [weak board] readModels in
                TodayFeatureReadState(
                    snapshot: readModels.todayWorkflowSnapshot,
                    catchUpCount: readModels.sidebarMetrics.catchUpCount,
                    missedTaskReview: readModels.missedTaskReview,
                    schedule: readModels.schedule,
                    projectTitlesByTaskID: Self.projectTitlesByTaskID(
                        todayTasks: readModels.todayWorkflowSnapshot.plan.tasks,
                        // ProjectBoard publishes the snapshot before rebuilding
                        // derived models. Reading it at this transaction boundary
                        // avoids publishing the intermediate old-model/new-snapshot pair.
                        projects: board?.snapshot.projects ?? []
                    )
                )
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$showsCompletedWorkflowTasks
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$selectedTaskID
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$todayCommandFeedback
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$todayScheduleDraft
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$dailyPlanningReview
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        // The decision deck and the day flow read these. Unsorted Inbox items
        // can change without touching any of Today's own read models.
        board.$snapshot
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$assistantQueueAttentionRows
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$inboxClassificationFeedback
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$externalScheduleEvents
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
        board.$googleCalendarSyncStatus
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleSynchronization()
            }
            .store(in: &observations)
    }

    /// Compatibility entry point for clients that only supplied the board.
    /// Runtime date/calendar providers remain injectable through the primary
    /// initializer used by the Today dashboard.
    @_disfavoredOverload
    public convenience init(board: ProjectBoardViewModel) {
        self.init(
            board: board,
        )
    }

    public func projectTitle(for task: ProjectBoardTask) -> String {
        projectTitlesByTaskID[task.id] ?? "Unknown Project"
    }

    public func startFocus(taskID: Int64) {
        performFeatureAction { board.startFocus(taskID: taskID) }
    }

    /// Starts the shared local Focus session before updating Board context so
    /// an unconfirmed replacement never changes the currently focused task.
    @discardableResult
    public func startFocusSession(
        taskID: Int64,
        durationSeconds: Int = 25 * 60,
        replaceExisting: Bool = false
    ) -> Result<FocusSessionRecord, FocusSessionError> {
        let result = focusSession.start(
            taskID: taskID,
            durationSeconds: durationSeconds,
            replaceExisting: replaceExisting
        )
        if case .success = result {
            performFeatureAction { board.startFocus(taskID: taskID) }
        }
        return result
    }

    public func toggleTaskCompletion(id: Int64) {
        performFeatureAction { board.toggleTaskCompletion(id: id) }
    }

    public func selectTask(id: Int64) {
        performFeatureAction { board.selectedTaskID = id }
    }

    public func setShowsCompletedWorkflowTasks(_ isShown: Bool) {
        performFeatureAction { board.setShowsCompletedWorkflowTasks(isShown) }
    }

    @discardableResult
    public func prepareTodayScheduleDraft(prioritizing taskID: Int64? = nil) -> TodayScheduleDraft? {
        performFeatureAction { board.prepareTodayScheduleDraft(prioritizing: taskID) }
    }

    public func enqueueTodayReminderDraft(for taskID: Int64) {
        _ = performFeatureAction { board.enqueueTodayReminderDraft(for: taskID) }
    }

    public func enqueueDailyPlanningActionDraft(kind: DailyPlanningActionDraftKind) {
        _ = performFeatureAction { board.enqueueDailyPlanningActionDraft(kind: kind) }
    }

    public func completeMissedTask(id: Int64) {
        performFeatureAction { board.preservingSelection { board.completeMissedTask(id: id) } }
    }

    public func rescheduleMissedTaskForToday(id: Int64) {
        performFeatureAction { board.preservingSelection { board.rescheduleMissedTaskForToday(id: id) } }
    }

    public func deferMissedTaskForLater(id: Int64) {
        performFeatureAction { board.preservingSelection { board.deferMissedTaskForLater(id: id) } }
    }

    public func answerInboxTask(id: Int64, with answer: InboxAnswer) {
        performFeatureAction { board.answerInboxTask(id: id, with: answer) }
    }

    public func undoInboxAnswer() {
        performFeatureAction { board.undoInboxAnswer() }
    }

    /// The calendar screen can leave the shared schedule on another week. Today
    /// always needs the week that contains the current day.
    public func showScheduleForToday(_ referenceDate: Date, calendar: Calendar) {
        performFeatureAction {
            board.refreshScheduleReadModel(around: referenceDate, calendar: calendar)
        }
    }

    private func performFeatureAction<Result>(_ action: () -> Result) -> Result {
        featureActionDepth += 1
        defer {
            featureActionDepth -= 1
            if featureActionDepth == 0 {
                applyStateIfChanged(Self.makeState(from: board))
            }
        }
        return action()
    }

    private func scheduleSynchronization() {
        guard featureActionDepth == 0, !hasScheduledSynchronization else { return }
        hasScheduledSynchronization = true
        // ProjectBoard may publish several fields inside one synchronous
        // mutation. Read the facade once on the next main-queue turn so Today
        // never exposes an intermediate selection/read-model combination.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hasScheduledSynchronization = false
            self.applyStateIfChanged(Self.makeState(from: self.board))
        }
    }

    private func applyStateIfChanged(_ nextState: TodayFeatureState) {
        guard nextState != state else { return }
        // One aggregate assignment gives SwiftUI one invalidation for one
        // logical Today change, even when several rendered fields changed.
        state = nextState
    }

    private static func makeState(from board: ProjectBoardViewModel) -> TodayFeatureState {
        let snapshot = board.derivedReadModels.todayWorkflowSnapshot
        return TodayFeatureState(
            snapshot: snapshot,
            catchUpCount: board.derivedReadModels.sidebarMetrics.catchUpCount,
            missedTaskReview: board.derivedReadModels.missedTaskReview,
            schedule: board.derivedReadModels.schedule,
            projectTitlesByTaskID: projectTitlesByTaskID(
                todayTasks: snapshot.plan.tasks,
                projects: board.snapshot.projects
            ),
            showsCompletedWorkflowTasks: board.showsCompletedWorkflowTasks,
            selectedTaskID: board.selectedTaskID,
            commandFeedback: board.todayCommandFeedback,
            scheduleDraft: board.todayScheduleDraft,
            dailyPlanningReview: board.dailyPlanningReview,
            integrationStates: TodayIntegrationStates(
                calendar: TodayIntegrationState.calendar(from: board.googleCalendarSyncStatus),
                slack: .notConnected
            ),
            waitingApprovals: board.assistantQueueAttentionRows,
            unsortedInbox: board.inboxReferenceTasks(for: .all, unprocessedOnly: true),
            inboxDestinations: board.snapshot.projects
                .filter { !$0.isArchived && $0.id != board.inboxProject?.id }
                .map { InboxDestination(id: $0.id, title: $0.title) },
            inboxFeedback: board.inboxClassificationFeedback,
            externalEvents: board.externalScheduleEvents
        )
    }

    private static func projectTitlesByTaskID(
        todayTasks: [ProjectBoardTask],
        projects: [ProjectBoardProject]
    ) -> [Int64: String] {
        let titlesByProjectID = Dictionary(
            uniqueKeysWithValues: projects.map { ($0.id, $0.title) }
        )
        // Cache only titles rendered by Today. This keeps project renames
        // reactive without making the feature observe the full board facade.
        return Dictionary(uniqueKeysWithValues: todayTasks.map { task in
            (task.id, titlesByProjectID[task.projectID] ?? "Unknown Project")
        })
    }
}
