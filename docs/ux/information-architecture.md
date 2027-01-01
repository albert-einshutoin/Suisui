# Information Architecture

How Suisui's windows and destinations divide responsibility, the modal rules they
follow, and the primary flows between them. Every claim below is grounded in
the current code (files cited inline); the final section lists honest gaps.
The rationale for feature access lives in [access-redesign.md](access-redesign.md).

## Window responsibilities

### Project Board window (`project-board`)

The main window (`Sources/SuisuiApp/Views/ProjectBoardView.swift`,
`ProjectWorkflow*.swift`).

There are three places (`ProjectBoardPlace` in
`Sources/SuisuiCore/App/ProjectBoardPlaces.swift`), always visible in the middle
of the toolbar (`ProjectBoardToolbarContent.swift`). There is no sidebar:

- **Today** (`ProjectWorkflowTodayView.swift`): one next-action card with its
  focus timer, then the decision deck ("waiting for your answer": approvals,
  missed tasks, untriaged Inbox items, one at a time), then untimed work and
  the day plan. The day's timeline sits beside it when there is room.
- **Schedule** (`ProjectWorkflowScheduleView.swift`): local schedule drafts,
  day/week/agenda/workload presentation, and reviewed Calendar handoff. All-day
  blocks open the time editor at 9:00 on their day.
- **Projects** (`ProjectBoardDetailViews.swift`): All Projects, then individual
  projects, Smart Lists, and a disclosure for completed and archived ones.

Four full lists sit behind the toolbar's More menu (`ProjectBoardDeepScreen`).
Each leads back to where it was opened:

- **Inbox** (`ProjectWorkflowInboxView.swift`): captured items and their triage.
- **Pending Actions** (`ProjectWorkflowAssistantQueueView.swift`): approval,
  execution, and recovery.
- **Completed** (`ProjectWorkflowDoneView.swift`): history, receipts, and recap.
- **Automation Activity** (`ProjectWorkflowAutomationActivityView.swift`): what
  ran and what came of it.

The same menu holds import, export, Calendar sync, automation review, the
terminal, and Settings. Only Inbox and Pending Actions show counts, because only
they wait for a person.

Every screen except Settings ends in the same field
(`ProjectBoardComposer.swift`). It adds to the open project, or to the Inbox
everywhere else, and it also hands a question or request to the conversation.
Two fixed buttons, Add and Ask, show both choices; the likelier one is
emphasised and takes Return. `⌘N` focuses the field from anywhere. The field is
hidden while the conversation is open, because the conversation has its own.

The default destination is **Today**
(`ProjectBoardSelectionPersistence.swift`: `defaultRawValue = "today"`). A new
window starts at the last screen used, except Settings. Saved
Today/Inbox/Projects/Review values remain readable; `review` and
`review:automation` select Pending Actions, and a saved `secretary` opens Today
with the conversation beside it.

`⌘1`–`⌘3` open the three places and `⌘4`–`⌘7` the four lists, in the order shown
above. `⌘J` opens and closes the conversation. Inbox classification keeps its
existing `⌃⌘1`–`⌃⌘4` shortcuts.

Owns:
- All task/project reading and mutation surfaces: workflow views per
  destination, kanban columns per project (`ProjectBoardDetail`), task and
  project editing via the inspector, board operation undo (⌘Z,
  `BoardOperationUndo.swift`).
- The command palette (⌘K, `CommandPaletteView.swift`), including quick
  Inbox task creation and content search.
- Assistant Queue review **and execution**: the Run button in
  `ProjectWorkflowAssistantQueueView.swift` calls
  `ProjectBoardViewModel.runAssistantQueueItem(id:)`, which drives
  `AssistantQueueExecutionCoordinator` and produces execution receipts.

Does not do: own task/project persistence or a second execution authority.
Destinations open the existing stores and review executor through their current views.

### Conversation panel (`conversation-panel`)

`Sources/SuisuiApp/Views/VoiceCaptureView.swift`, three stacked zones, opened
beside the current screen in the Project Board. Below 1020 pt of window width it
covers the screen instead. It is not a destination: closing it leaves the user
where they were. It and the details panel are never open together.

Owns:
- Capture (Zone 1): record/stop, typed transcript editing, Save to Inbox,
  Ask (workspace Q&A), Generate Plan, low-latency agent mode.
- Interpretation (Zone 2): streaming plan preview, routed intent preview,
  clarification Q&A, workspace answer display and TTS replay.
- Review handoff (Zone 3): plan preview, Assistant Queue panel with
  Approve / Defer / Reject and "Open Assistant Queue".

Does not do: execution. `VoiceCaptureViewModel.approveAssistantQueueItem`
only advances queue state and persists it; running an approved item happens
in the Project Board's Assistant Queue view. The capture placeholder states
the boundary: "Inbox captures stay local. Plans wait in Pending Actions
before execution."

### Settings window

`Sources/SuisuiApp/Views/SettingsView.swift`. Six tabs
(`enum SettingsTab`): **Overview, Appearance, AI, MCP, Sync, Privacy**.

Owns:
- Two-tier disclosure: MCP and Sync are advanced tabs, hidden until the
  `suisui.settings.showAdvanced` toggle (`@AppStorage`, default off) is
  enabled; leaving advanced mode while on MCP/Sync falls back to Overview.
- Provider configuration and readiness (API keys in Keychain), voice model
  management, notification/quiet-hours preferences, backup/restore,
  diagnostics export, developer mode, launch-at-login, data location.
- Overview is a single form: each capability is one status row, and the rows
  that need attention come first. No tab repeats that list beside its form:
  AI shows the selected provider's status (`ai-provider-readiness-row`) and
  folds the others (`ai-provider-readiness-summary`). Results of any settings
  action show once below every tab (`settings-notice`). Appearance stays
  control-layer only (Liquid Glass theme/language pickers) and never shows
  a fake “Save Changes” hero — preference writes apply immediately.
- Typed values that need saving share one Save button in the bar below the tab
  (`settings-save-button`), shown only while something is unsaved.

Sample vocabulary mapping (marketing mock → product TabView):

| Sample label | Product tab / surface |
| --- | --- |
| 一般 / General | Overview |
| AIとモデル / AI & Models | AI |
| 音声 / Voice | AI (STT/TTS + voice models) |
| 連携 / Integrations | Sync + MCP (advanced) and Overview readiness tiles |
| セキュリティ / Security | Privacy |
| データ / Data | Privacy (data location / backup) |

Does not do: task or plan content display — Overview shows status labels
only, and diagnostics/backup surfaces deal in counts and files, not rows.
Does not do: fake Pro badges or a Settings-wide Save Changes CTA.

### Menu bar panel

`MenuBarExtra` in `Sources/SuisuiApp/SuisuiApp.swift`; panel content in
`Sources/SuisuiApp/Views/MenuBarPanel.swift`.

Owns:
- Glanceable summary: label badge with overdue count when > 0; panel card
  with Today / Overdue / This Week counts and up to three recent projects
  (`Sources/SuisuiCore/App/MenuBarSummary.swift`).
- Quick capture to Inbox: one text field + Add (⌘↩) via
  `MenuBarQuickCaptureController` (creates a backlog task in the Inbox
  project, with natural-language due-date parsing).
- Window shortcuts: the summary card opens Today, each recent project opens
  itself, and buttons open Secretary, Schedule, and
  Pending Actions. A gear button opens Settings.

Does not do: task editing, plan review, or execution — every affordance
either captures one Inbox task or routes to a full window.

## Modal usage rules (as they exist)

- **Sheets** are used for self-contained create/edit flows that block their
  window. Below 1180 pt the task/project editor also opens as one. The others: the smart list editor
  (`.sheet(isPresented: $isPresentingSmartListEditor)` →
  `SmartListEditorSheet`, `ProjectBoardView.swift` /
  `ProjectBoardSmartListViews.swift`), first-run onboarding
  (`.sheet(isPresented: $isOnboardingPresented)` → `OnboardingWelcomeView`,
  `SuisuiApp.swift`), and the development automation review panel
  (`.sheet(item: $developmentAutomationReviewSheet)` → `ActionReviewPanel`,
  `ProjectBoardView.swift`).
- **Inspector** is the task/project editing surface, not a sheet:
  `.inspector(isPresented:)` in `ProjectBoardView.swift` hosts
  `TaskInspectorView` or `ProjectInspectorView` beside the content from
  1180 pt; narrower windows show the same editor as a sheet.
- **Confirmation dialogs** guard destructive or externally visible actions
  only: "Delete MCP Server" and "Disconnect Google Calendar" (both
  `role: .destructive`, `SettingsView.swift`), "Sync due tasks to Google
  Calendar?" (external write, `ProjectBoardView.swift`), and "Restore from
  backup?" (`SettingsView.swift` — additive confirm, message states
  "Existing data is never changed or deleted"). Task/project delete and
  archive use an inline two-step destructive confirmation inside the
  inspector (`InspectorDestructiveConfirmation`, `ProjectBoardView.swift`)
  rather than a dialog.

## Primary flows

### Thought → voice → review → board

```mermaid
sequenceDiagram
    participant U as User
    participant V as Conversation panel
    participant Q as Assistant Queue (store)
    participant B as Project Board window
    U->>V: speak or type a command
    V->>V: transcribe, route intent, generate plan (provider)
    V->>U: Zone 3 review (plan preview + queue panel)
    U->>V: Approve
    V->>Q: state -> approved (no execution)
    U->>V: Open Assistant Queue
    V->>B: open project-board + queue open request
    B->>B: select Assistant Queue destination
    U->>B: Run
    B->>Q: execute via AssistantQueueExecutionCoordinator
    B->>U: execution receipt on the queue row
```

Verified in `VoiceCaptureView.swift` (`postAssistantQueueOpenRequest`),
`ProjectBoardView.swift` (`handleAssistantQueueOpenRequest`), and
`ProjectWorkflowAssistantQueueView.swift` (Run →
`runAssistantQueueItem(id:)`).

### Morning digest → Today → work

```mermaid
flowchart LR
    W[DeadlineWatcherRuntime tick\n8s after launch, every 30 min] --> D[MorningDigestScheduler\ncount-only notification, from 09:00]
    D --> N[User taps notification]
    N --> R[SuisuiNotificationResponder\nposts digest-opened]
    R --> T[Scene coordinator requests Today + ensure board window visible]
    T --> B[Project Board on Today]
```

Verified in `Sources/SuisuiCore/Deadline/MorningDigest.swift` (one
count-only digest per day, hour ≥ 9),
`Sources/SuisuiApp/Composition/DeadlineWatcherRuntime.swift` and
`NotificationInteractionRuntime.swift`, and the app delegate observer in
`SuisuiApp.swift` (`ProjectBoardSceneCoordinator.shared.requestOpen(route: .primary(.today))`).

### Weekly review (notification-only today)

```mermaid
flowchart LR
    W[DeadlineWatcherRuntime tick] --> S[WeeklyReviewSummaryScheduler\nFriday from 16:00, once per ISO week]
    S --> N["Notification: 'X completed this week, Y still open.'"]
    N --> T[Tap lands on board Today\nsame handler as the daily digest]
    T -.->|future| R[Dedicated weekly review surface\ndoes not exist yet]
```

Verified in `Sources/SuisuiCore/Deadline/WeeklyReviewSummary.swift`
(schedule-only, count-only body) and
`NotificationInteractionRuntime.swift`, where `suisui-weekly-review-`
notification taps share the daily digest branch and therefore open Today.
**Future marker:** there is no weekly-review window or destination; the
notification is currently the entire feature.

## MVP0 surface inventory

The target is 17 product groups, not 17 windows. A group may be a nested
workflow or a settings tab. Recovery-only views, the app shell, and Web Surface
definitions are implementation surfaces and are not counted as product screens.
Each function carries its own current MVP0 decision and exact code owner:
`reuse` keeps the owner and route, `move` puts an existing capability under a
canonical group, `change` keeps the capability but changes its contract, `add`
is a missing capability, and `remove` deletes a duplicate route after its
replacement is reachable. For `move`, the arrow between two files records the
current owner and intended destination; an owner that does not exist yet stays
in the phase handoff table instead of being presented as current code evidence.

| Product group | Function decisions and exact owners | Domain authority |
| --- | --- | --- |
| Project Board common | Search `[reuse → CommandPalette.swift + CommandPaletteView.swift]`; task add `[reuse → ProjectBoard.swift + ProjectBoardView.swift]`; Voice Capture entry `[reuse → ProjectBoardView.swift]`; Inspector `[reuse → ProjectBoardInspectors.swift + ProjectBoardView.swift]`; Undo `[reuse → BoardOperationUndo.swift + ProjectBoard.swift]`; Review notification `[change → AssistantQueue.swift + ProjectBoard.swift]` | `ProjectBoard` / Work Management stores |
| Today | Today/overdue `[reuse → TodayFeatureViewModel.swift + ProjectWorkflowTodayView.swift]`; Current Focus `[reuse → TodayDashboardView.swift + TodayFeatureViewModel.swift]`; Next Tasks `[reuse → TodayDashboardView.swift + TodayFeatureViewModel.swift]`; scheduled tasks `[reuse → TodayDashboardView.swift + TodayFeatureViewModel.swift]`; Needs Attention `[reuse → TodayDashboardView.swift + TodayFeatureViewModel.swift]`; quick add `[reuse → ProjectBoardComposer.swift + ProjectBoard.swift]`; Catch Up `[reuse → ProjectWorkflowTodayView.swift + ProjectBoard.swift]` | Today snapshots + Work Management |
| Inbox | Capture list `[reuse → ProjectWorkflowInboxView.swift + ProjectBoard.swift]`; quick add `[reuse → ProjectBoardComposer.swift + ProjectBoard.swift]`; select/note `[reuse → ProjectWorkflowInboxView.swift + ProjectBoard.swift]`; project assignment `[reuse → ProjectWorkflowInboxView.swift + InboxTriage.swift]`; Today `[reuse → ProjectWorkflowInboxView.swift + InboxTriage.swift]`; Schedule `[reuse → ProjectWorkflowInboxView.swift + InboxTriage.swift]`; Later `[reuse → ProjectWorkflowInboxView.swift + InboxTriage.swift]`; delete `[reuse → ProjectWorkflowInboxView.swift + ProjectBoard.swift]`; Undo `[reuse → BoardOperationUndo.swift + ProjectBoard.swift]`; continuous triage `[change → InboxTriage.swift + VoiceCommandRouter.swift]` | Work Management / Inbox triage |
| Projects Portfolio | Active projects `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; progress `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; due date `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; next action `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; archived projects `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; project creation `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]` | Project store |
| Project Detail | Board/List `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; Flow (attention-ordered, read-only) `[reuse → ProjectBoardFlowView.swift + ProjectBoardFlow.swift]`; task CRUD/move `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; project edit `[reuse → ProjectBoardInspectors.swift + ProjectBoard.swift]`; project summary `[reuse → ProjectBoardDetailViews.swift + ProjectBoard.swift]`; task Inspector `[reuse → ProjectBoardInspectors.swift + ProjectBoard.swift]`; related material `[move → ProjectWorkflowInboxView.swift → ProjectBoardInspectors.swift]` | Project/Task stores + evidence references |
| Smart List | Blocked `[add → SmartLists.swift]`; Unscheduled `[add → SmartLists.swift]`; No Project `[add → SmartLists.swift]`; Someday `[add → SmartLists.swift]`; Due this week/High priority/Overdue presets `[remove → SmartLists.swift]`; custom lists in Projects `[reuse → ProjectBoardDetailViews.swift + ProjectBoardSmartListViews.swift]` | Smart List definitions + Task store |
| Schedule | Week view `[reuse → ProjectWorkflowScheduleView.swift + ScheduleTimelineGeometry.swift]`; external Apple Calendar events `[reuse → ProjectBoard.swift + EventKitToolClients.swift]`; task time blocks `[reuse → ProjectWorkflowScheduleView.swift + ProjectBoard.swift]`; unscheduled tasks `[reuse → ProjectWorkflowScheduleView.swift + ProjectBoard.swift]`; AI placement proposal `[reuse → ProjectWorkflowScheduleView.swift + ProjectBoard.swift]`; Calendar apply handoff to Review `[move → ProjectWorkflowScheduleView.swift → ProjectWorkflowAssistantQueueView.swift]` | Schedule cockpit + Planning + reviewed-action executor + Calendar adapter |
| Completed | Completion history `[reuse → ProjectWorkflowDoneView.swift + ProjectBoard.swift]`; reopen task `[reuse → ProjectWorkflowDoneView.swift + ProjectBoard.swift]`; follow-up creation `[reuse → ProjectWorkflowDoneView.swift + ProjectBoard.swift]`; simple recap `[reuse → ProjectWorkflowDoneView.swift + WorkManagementAnalytics.swift]` | Work Management / completion history |
| Review / Pending Actions | External-write/high-risk diff `[change → ActionReviewPanel.swift + ReviewSession.swift]`; edit `[change → ActionReviewPanel.swift + ReviewSession.swift]`; Approve & Run `[change → ProjectWorkflowAssistantQueueView.swift + AssistantQueueExecutionCoordinator.swift]`; Reject `[change → ProjectWorkflowAssistantQueueView.swift + AssistantQueue.swift]`; failure recovery `[change → ProjectWorkflowAssistantQueueView.swift + AssistantQueue.swift]` | Assistant Queue execution coordinator + receipts |
| Voice Quick Capture | Record `[change → VoiceCaptureView.swift + VoiceCaptureViewModel.swift]`; transcription `[change → VoiceCaptureView.swift + VoiceCaptureViewModel.swift]`; correction `[change → VoiceCaptureView.swift + VoiceCaptureViewModel.swift]`; intent confirmation `[change → VoiceCaptureViewModel.swift + VoiceCommandRouter.swift]`; one clarification `[change → VoiceCaptureViewModel.swift + VoiceCommandRouter.swift]`; Inbox/Task save `[change → VoiceCaptureViewModel.swift + AssistantQueue.swift]` | Speech providers + Inbox/Assistant Queue |
| Settings: Overview | AI readiness `[reuse → SettingsStatusOverviewView.swift + SettingsReadinessPresentation.swift]`; Apple Calendar readiness summary `[reuse → SettingsStatusOverviewView.swift + SettingsReadinessPresentation.swift]`; Voice readiness `[reuse → SettingsStatusOverviewView.swift + SettingsReadinessPresentation.swift]`; Notification readiness `[reuse → SettingsStatusOverviewView.swift + SettingsReadinessPresentation.swift]`; Advanced toggle `[reuse → SettingsView.swift]` | `AppSettingsModel` / readiness presentation |
| Settings: Appearance | Theme `[reuse → SettingsAppearanceSection.swift]`; language `[reuse → SettingsAppearanceSection.swift]` | `AppSettingsModel` |
| Settings: AI & Voice | Provider/auth `[reuse → SettingsAIFeatureView.swift]`; STT/TTS `[reuse → SettingsAIFeatureView.swift + VoiceModelManagement.swift]`; basic model `[reuse → SettingsAIFeatureView.swift + VoiceModelManagement.swift]`; shortcut `[reuse → SettingsAIFeatureView.swift + ShortcutRegistration.swift]` | Keychain-backed settings + speech providers |
| Settings: Calendar | Apple Calendar readiness detail `[move → SettingsStatusOverviewView.swift → SettingsView.swift]`; permission guidance `[move → SettingsStatusOverviewView.swift → SettingsView.swift]`; Review-gated apply explanation `[add → SettingsView.swift]`; Google Calendar auth/disconnect, calendar selection, and live sync `[reuse → SettingsSyncFeatureView.swift]` under Advanced/Post-MVP #434 | EventKit Calendar adapter + settings; Google Calendar Keychain/sync remains Post-MVP |
| Settings: Privacy | Audio retention `[reuse → SettingsPrivacyFeatureView.swift + SettingsFeatureViews.swift]`; retention policy `[reuse → SettingsPrivacyFeatureView.swift + SettingsFeatureViews.swift]`; quiet hours `[reuse → SettingsPrivacyFeatureView.swift + SettingsFeatureViews.swift]`; backup `[reuse → SettingsPrivacyFeatureView.swift + SettingsFeatureViews.swift]`; data location `[reuse → SettingsPrivacyFeatureView.swift + SettingsFeatureViews.swift]` | Privacy/settings stores |
| Menu Bar | Overdue summary `[reuse → MenuBarSummary.swift + MenuBarPanel.swift]`; Inbox quick add `[reuse → MenuBarQuickCaptureController.swift + MenuBarPanel.swift]`; Today open `[reuse → MenuBarPanel.swift + ProjectBoardSceneCoordinator.swift]`; Voice Capture entry `[reuse → MenuBarPanel.swift + ProjectBoardSceneCoordinator.swift]` | Work Management read model + route coordinator |
| Onboarding | First capture `[add → OnboardingWelcomeView.swift]`; first triage `[add → OnboardingWelcomeView.swift]`; optional AI `[reuse → OnboardingWelcomeView.swift + FirstRunOnboarding.swift]`; optional Apple Calendar `[add → OnboardingWelcomeView.swift]`; completion `[change → OnboardingWelcomeView.swift + OnboardingExperience.swift]` | Onboarding gate + Work Management |

### Removal and containment decisions

These are the current candidates for reducing visible product surface. A
`remove` decision applies to a duplicate entry point, not to the underlying
data or recovery mechanism.

| Current candidate | Decision | Replacement / reason |
| --- | --- | --- |
| `review:automation` as a primary destination and `ProjectWorkflowAutomationActivityView.swift` as a separate product area | remove from primary navigation | Automation Activity opens from Pending Actions and reuses the complete receipt history, search, and export, including receipts without a Queue ID. Persisted `review:automation` links still open it, with Pending Actions selected. |
| Voice Conversation workspace as a second capture product screen | move to recovery/evidence only | `VoiceCaptureView.swift` owns Quick Capture; `VoiceTaskConversationWorkspaceView.swift` remains reachable only when a conversation must be recovered or inspected. |
| Launch-recovery views and recovery sheets | contain, do not count | `ProjectBoardLaunchRecoveryViews.swift` is a shell/recovery implementation surface, not a product group. |
| MCP and Sync as always-visible Settings areas | move under Advanced | Keep the existing tabs for supported builds, but hide them behind the Advanced toggle and do not advertise unsupported readiness. |
| Web Surface definitions and visual-fixture routes | contain, do not count | They provide evidence or integration surfaces; they are not user-facing product screens. |

### Phase handoff candidates

These are starting points, not permission to broaden a later issue. Each phase
begins with the smallest listed focused test and expands only when its changed
dependency path requires it.

| Issue | Candidate files | Minimum focused tests |
| --- | --- | --- |
| #613 Review boundary | `ProjectWorkflowAssistantQueueView.swift`, `ActionReviewPanel.swift`, `AssistantQueue.swift` | `AssistantQueueExecutionTests`, then `ReviewSessionTests` for approval/edit changes |
| #408 Local Triage | `VoiceCommandRouter.swift`, `InboxTriage.swift`, new `LocalTriage.swift` only if the shared pure evaluator is needed | new `LocalTriageTests`, then `VoiceCommandRouterTests` for the Voice adapter |
| #614 Voice Quick Capture | `VoiceCaptureView.swift`, `VoiceCaptureViewModel.swift`, `VoiceTaskConversationWorkspaceView.swift` | `VoiceCaptureViewModelTests`, then the affected cases in `AppExperienceSourceTests` |
| #615 Schedule / Calendar | `ProjectWorkflowScheduleView.swift`, `ProjectBoard.swift`, `EventKitToolClients.swift`, `ProjectWorkflowAssistantQueueView.swift` | affected Schedule cases in `ProjectBoardStoreTests`, then `AssistantQueueExecutionTests` for execution handoff |
| #616 Core surfaces | the row owners above; delete only routes explicitly marked `remove` | the affected cases in `ProjectBoardPrimaryNavigationTests` or `AppExperienceSourceTests`; add `AppSettingsTests`, `OnboardingExperienceTests`, or `MenuBarSummaryViewModelTests` only for their changed surface |
| #617 Product loop evidence | `AppExperienceSourceTests.swift`, `AccessibilityFocusPathAuditTests.swift`, and current-source runtime evidence scripts | the missing product-loop case only, then `check_security_regressions.sh` for the external-write boundary |

The inventory deliberately keeps existing stores, coordinators, and platform
adapters. It does not create a second Task/Review/Calendar authority. The
resulting ownership graph is:

```mermaid
flowchart LR
  subgraph UI["17 product groups"]
    Board["Project Board common"]
    Today[Today]
    Inbox[Inbox]
    Projects["Projects Portfolio"]
    Detail["Project Detail"]
    Smart["Smart List"]
    Schedule[Schedule]
    Done[Completed]
    Review["Review / Pending Actions"]
    Voice["Voice Quick Capture"]
    SettingsOverview["Settings: Overview"]
    SettingsAppearance["Settings: Appearance"]
    SettingsAI["Settings: AI & Voice"]
    SettingsCalendar["Settings: Calendar"]
    SettingsPrivacy["Settings: Privacy"]
    Menu["Menu Bar"]
    Onboarding[Onboarding]
  end

  subgraph Feature["Feature / use case owners"]
    WorkF["Work Management / ProjectBoard"]
    TodayF[TodayFeature]
    InboxF[InboxTriage]
    ReviewF["Assistant Queue / Review"]
    VoiceF[VoiceCapture]
    ScheduleF[ScheduleCockpit]
    SettingsF[SettingsReadiness]
    RouteF["Route / Scene Coordinator"]
  end

  subgraph Domain["Domain / authority"]
    Work["Task + Project stores"]
    Planning[Planning]
    Speech["STT / TTS"]
    Execution["Canonical reviewed-action executor"]
    Calendar["Calendar adapter"]
    Receipt["Receipt / recoverable failure"]
    Preferences["App settings + Keychain"]
  end

  Board --> WorkF
  Today --> TodayF
  Inbox --> InboxF
  Projects --> WorkF
  Detail --> WorkF
  Smart --> WorkF
  Schedule --> ScheduleF
  Done --> WorkF
  Review --> ReviewF
  Voice --> VoiceF
  SettingsOverview --> SettingsF
  SettingsAppearance --> SettingsF
  SettingsAI --> SettingsF
  SettingsCalendar --> SettingsF
  SettingsPrivacy --> SettingsF
  Menu --> RouteF
  Onboarding --> RouteF

  WorkF --> Work
  TodayF --> Work
  TodayF --> Planning
  InboxF --> Work
  ReviewF --> Execution
  VoiceF --> Speech
  VoiceF --> ReviewF
  ScheduleF --> Planning
  ScheduleF --> ReviewF
  Execution --> Calendar
  Execution --> Receipt
  SettingsF --> Preferences
  RouteF --> WorkF
  RouteF --> VoiceF
```

The normal product path is therefore `Capture -> Interpret -> Review -> Move
-> Evidence`: Inbox/Menu Bar/Voice capture owns intake, Review owns approval,
the canonical executor owns external writes, and receipts remain visible in
Review or Completed. No direct-write edge exists from Capture, Today, Schedule,
or Voice.

## Gaps and tensions

- **Knowledge frames have no viewing surface.** The command palette finds
  them in content search but "Knowledge frames do not have a dedicated view
  yet" (`CommandPaletteView.swift`); executing that palette action just
  closes the palette (`ProjectBoardView.swift`). They are effectively
  write/import-only (backup restore) plus search snippets.
- **Weekly review has no destination.** The Friday notification's tap falls
  through to Today; nothing shows more than the two counts in its body.
- **Workspace Q&A answers are ephemeral.** `workspaceAnswer` is in-memory
  state on `VoiceCaptureViewModel`; answers are lost on clear/new capture
  and are never persisted or linked to tasks.
- **Menu bar quick capture is deliberately narrow.** Inbox-only, backlog
  status, no project targeting — by design it skips queue/receipt/connector
  runtimes (`MenuBarQuickCaptureController.swift`), so triage always
  happens later on the board.
- **Secretary approves but never runs.** Running an approved item happens in
  Pending Actions (`⌘5`) or in Today's decision deck, where `Approve & Run` is a
  single action. This is an intentional safety boundary; whether Secretary
  should offer the same action is still an open product decision.
