# Suisui Domain Boundaries

This document defines the current ownership areas for Suisui before broad
refactoring starts. It is intentionally conservative: Phase 0 documents and
tests boundaries first, then later PRs can move code without changing behavior,
release evidence, accessibility identifiers, localization keys, or
approval-before-execution guarantees.

## Dependency Direction

Allowed direction:

`UI/platform surfaces -> domain view models/snapshots -> domain services/ports -> infrastructure adapters`

The reverse direction is not allowed. Core and non-app runtime targets must not
import SwiftUI, AppKit, EventKit, AVFoundation, AuthenticationServices, Sparkle,
or SwiftTerm. SwiftUI feature views must not construct SQLite stores directly.
OAuth, network, Keychain, EventKit, and similar runtime adapters must stay in
app composition or adapter files.

## Local Workspace Implementation Owners

The macOS client stays in one process. No frontend/backend server split is
needed for local work. The dependency direction above applies within it.

| Responsibility | Current owner |
| --- | --- |
| Board state, initial load, selection, typed failure/retry | `Sources/SuisuiCore/App/ProjectBoard.swift` |
| Capture values shared by Inbox, menu bar, and palette | `WorkManagement/InboxTaskDraft.swift`, `QuickCaptureDraft.swift` |
| Atomic Inbox creation, triage, task/project persistence | `WorkManagement/WorkManagementStore.swift`, `WorkManagementSQLiteStore.swift` |
| Today, missed work, priority and time-block decisions | `WorkManagement/LocalPlanningPolicy.swift` |
| Work dates, review ranking and history | `WorkManagement/WorkDates.swift`, `TaskReviewCandidate.swift`, `WorkManagementAnalytics.swift` |
| Configured day boundaries for reminders and periodic checks | `Deadline/DeadlineCalendar.swift` |
| Board value/read models | `WorkManagement/ProjectBoardReadModels.swift`, `ProjectBoardPresentationModels.swift` |
| Inbox, task commands, undo, local schedule, Today | `App/ProjectBoard/ProjectBoard+Inbox.swift`, `+Tasks.swift`, `+Undo.swift`, `+Schedule.swift`, `+Today.swift` |
| Read-model publication and cache invalidation | `App/ProjectBoard/ProjectBoard+ReadModels.swift`, `+PlanningPolicy.swift` |
| Reviewed draft translation and task automation | `App/ProjectBoard/ProjectBoard+ReviewDrafts.swift`, `+ReviewDraftPolicy.swift`, `+TaskAutomation.swift` |
| Queue execution, receipts, external integration | `App/ProjectBoard/ProjectBoard+AssistantQueue.swift`, `+Receipts.swift`, `+Integrations.swift` |
| Developer automation review and progress | `App/ProjectBoard/ProjectBoard+DeveloperReviews.swift`, `+DeveloperProgress.swift`, `+DeveloperReviewPolicy.swift`, `DeveloperMode/ProjectDevelopmentPresentation.swift` |
| Asynchronous content search and state | `App/CommandPaletteSearchViewModel.swift`, `Tools/CommandPaletteContentSearch.swift` |
| macOS shell, platform layout, commands, display values | `SuisuiApp/Views/ProjectBoardView.swift`, `ProjectBoardPlatformPresentation.swift`, `ProjectBoardCommands.swift`, `ProjectBoardDisplay.swift` |
| Previewed date editing, read-only knowledge destination | `SuisuiApp/Views/QuickCaptureDatePreview.swift`, `KnowledgeFramePreviewView.swift` |
| Local failure text and redaction | `WorkManagement/LocalWorkspaceFailureMessage.swift`, board `recordFailure` |

Core paths in this table are relative to `Sources/SuisuiCore`. The feature
extensions are one presentation facade, not independent stores or execution
engines. Their module-only members let those owners implement the facade;
clients outside Core still receive read-only published state. Failure is a
single typed state; `errorMessage` is a read-only projection, not a second
synchronized error channel.

An Inbox draft always enters one atomic store command, including explicit
triage metadata. Capturing a due date does not itself classify the input as
processed. The title-only Store convenience method simply constructs that
same canonical draft. UI parses input once, edits the displayed draft, and
saves those exact values. Removing date interpretation retains the raw words.

A content lookup throws on storage failure. Presentation exposes loading,
empty success, and redacted failure independently. Request identity and task
cancellation reject late results. Knowledge results open the exact searched
local content in a read-only preview, with no second network/file operation.
Origin-tagged board notifications avoid a redundant refresh in the writing
scene while keeping other scenes and untagged external changes up to date.

Project Board owns the current workspace grant and artifact registration.
For a user-requested link history check it validates the selected direct link
and security-scoped bookmark, inspects metadata without following symlinks,
and checks the same grant again before displaying a result. The local graph
receives opaque references and registration time only. Missing access or
incomplete evidence cannot establish delivery or a negative history result.

## Domain Table

| Domain | Owns | Current code area | Boundary rule |
| --- | --- | --- | --- |
| Work Management | Projects, tasks, milestones, inbox capture, due work, done follow-up state, board snapshots, and local-first task lifecycle rules. | `Sources/SuisuiCore/App/ProjectBoard.swift`, `ProjectMilestones.swift`, `InboxCapture.swift`, `DailyWorkloadDashboard.swift`, `WeeklyScheduleCockpit.swift`, `DoneFollowUpActionDraft.swift`, `ExternalTaskInterop.swift` | Owns business decisions and persistence contracts. It can depend on stores/protocols but not SwiftUI/AppKit. UI receives snapshots/actions, not raw SQLite ownership. |
| Planning & Schedule | Today planning, missed work, daily workload, weekly cockpit, schedule drafts, calendar apply request shape, and local scheduling recommendations. | `DailyPlanning*.swift`, `DailyWorkloadDashboard.swift`, `WeeklyScheduleCockpit.swift`, `MissedTaskReview.swift`, `ProjectWorkflowTodayView.swift`, `ProjectWorkflowScheduleView.swift`, `ProjectWorkflowCatchUpView.swift` | Depends on Work Management and calendar ports, not concrete EventKit/Google clients or SwiftUI-owned persistence. Calendar writes stay approval-first. |
| Workflow Surfaces | Today, Schedule, Catch Up, Done, Inbox, Assistant Queue, inspector, toolbar, voice/review panels, menu bar panel, launch recovery, and settings presentation state. | `Sources/SuisuiApp/Views/ProjectWorkflow*View.swift`, `ProjectBoardComposer.swift`, `ProjectBoardTaskRow.swift`, `ProjectBoardView.swift`, `TerminalPanelView.swift`, `SettingsView.swift`, `VoiceCaptureView.swift`, `ActionReviewPanel.swift`, `MenuBarPanel.swift`, `ProjectBoardLaunchRecoveryViews.swift` | Owns SwiftUI layout and accessibility identifiers. It must call view models or injected closures instead of constructing persistence, OAuth, network, or EventKit adapters. |
| App Shell and Runtime Composition | Application launch, scene wiring, migrations, store factories, provider factories, settings runtime factories, and platform permission snapshots. | `Sources/SuisuiApp/SuisuiApp.swift`, `Sources/SuisuiApp/Composition/*`, `Sources/SuisuiApp/Adapters/*`, `Sources/SuisuiCore/Database/*` | Owns composition roots and platform adapter selection. It may instantiate SQLite, Keychain, EventKit, UserDefaults, and OAuth/network runtime services when kept out of feature view files. |
| Automation and Approval | Review-before-execution, assistant queue payload translation, assistant queue execution, task auto-execution policy, receipts, cost previews, and audit trail redaction. | `Sources/SuisuiCore/App/AssistantQueueAutomationPlanFactory.swift`, `AssistantQueueExecutionCoordinator.swift`, `AssistantQueueExecution.swift`, `TaskAutoExecution.swift`, `ExecutionReceipt*.swift`, `CostPreview.swift`, `Review/*`, `Audit/*` | Owns approval state transitions and auditable execution. UI can request review or approval, but execution remains behind domain services and explicit approval tokens. Payload-to-plan translation stays separate from queue execution and receipt persistence. |
| Integrations and Sync | Google Calendar readiness/sync, EventKit links, reminders, notifications, MCP registration/execution, SaaS connectors, and cloud sync boundaries. | `Sources/SuisuiCore/App/Sync*.swift`, `ExternalTaskInterop.swift`, `Sources/SuisuiGoogleCalendarRuntime/*`, `Sources/SuisuiCore/ExternalMCP/*`, `Sources/SuisuiCore/Tools/*`, `Sources/SuisuiApp/Adapters/EventKitToolClients.swift` | Owns external side effects behind ports/adapters. Secrets stay in `SecretStore`, Keychain, OAuth credential stores, or redacted audit payloads; feature views never materialize raw tokens. |
| Voice and Assistant Intake | Speech-to-text, text-to-speech, voice capture, clarification, command routing, inbox voice triage, and assistant request intake. | `Sources/SuisuiCore/Voice/*`, `Sources/SuisuiCore/App/InboxVoiceTriageCommand.swift`, `Sources/SuisuiApp/Adapters/AVFoundation*.swift` | Owns voice command interpretation and draft creation. Platform audio adapters remain in app adapters; domain command routing stays UI-framework-free. |
| Knowledge & Documents | Knowledge frames, vector indexes, artifacts, document-scoped automation, generated drafts, and source-bound evidence references. | `Sources/SuisuiCore/Knowledge/*`, `Sources/SuisuiCore/Artifacts/*`, `DocumentScopedAutomation.swift`, `ProjectTaskKnowledgeTools.swift` | Cross-domain references use stable evidence/artifact IDs or redacted paths. UI and automation should not pass raw local paths where an artifact/evidence reference is available. |
| Settings, Entitlements & Billing | App settings, provider readiness, task automation settings, entitlements, managed AI usage, and billing-facing usage snapshots. | `AppSettings*.swift`, `Entitlements.swift`, `ManagedAI*.swift`, `Sources/SuisuiApp/Views/SettingsView.swift` | Local non-secret configuration may use settings stores. Secrets stay behind `SecretStore`/Keychain/OAuth stores, and readiness rows expose presentation-safe state only. |
| Persistence, Security & Audit | SQLite connection/migrations, concrete stores, secret store abstractions, redaction, keychain access, permissions, and audit log writers. | `Sources/SuisuiCore/Database/*`, `Sources/SuisuiCore/Security/*`, `Sources/SuisuiCore/Audit/*`, `SQLite*Store` implementations | Infrastructure adapters may depend on SQLite, filesystem, Keychain, URLSession, or platform APIs only behind explicit ports. Errors and audit payloads are redacted before reaching UI. |
| Developer Mode and OSS Operations | Local development workflows, repository file access, PR/issue creation, verification commands, release readiness evidence, and CLI read-only reporting. | `Sources/SuisuiCore/DeveloperMode/*`, `Sources/SuisuiCore/App/SuisuiHarness.swift`, `script/*`, `docs/quality/*`, `docs/release/*` | Owns OSS automation and evidence generation. It may use local process/filesystem abstractions, but secrets must be redacted and destructive operations remain approval-gated. |

## Local decision and adapter boundaries

These owners share the SuisuiCore target. Their callers retain the existing
storage, approval and execution paths.

| Input and output | Owner | Caller responsibility |
| --- | --- | --- |
| Board tasks and local day → ordered work, missed reasons and time blocks | `WorkManagement/LocalPlanningPolicy.swift` | The board supplies review history and displays read failures. The immediate queue preserves the order of the full review list. |
| Capability, readiness, data zone and network state → eligible and excluded provider IDs with reasons | `ModelRouting/ProviderEligibility.swift` | Voice triage owns the transcript, route and required approval. Duplicate IDs are excluded as a group. |
| Resolved intents and answers → validated answer, review draft or block | `Conversation/VoiceTaskConversationPlan.swift`, `VoiceTaskConversationContracts.swift` | The orchestrator serializes turns, persists state and coordinates publication. |
| Search terms → bounded tokens and literal match expressions | `Knowledge/LocalSearchQuery.swift` | Each store owns ordering, page traversal and source validation. Repository indexing retains its own character classification. |
| Search query and mode → ranked evidence | `Knowledge/HybridKnowledgeRetriever.swift` | Text, vector and embedding adapters retain their own access controls. Project memory and WeKnora keep separate approval paths. |
| Query, mode and expected IDs → top-result match and elapsed time | `Evaluation/RetrievalEvaluation.swift` | The evaluator accepts a throwing lookup. No hit is a miss. A lookup failure stops the run. |
| Proposed document drafts → reviewable drafts and cited sources | `Knowledge/DocumentDeliverableReview.swift` | The task planner and the document evaluation runner share a path comparison key. Comparing names grants no filesystem access. |
| Review operation → tool and stable review ID | `DeveloperMode/DevelopmentPRPublishWorkflow.swift` | Voice and board callers prepare drafts. Push and PR creation share workspace checks while retaining their own approval and remote checks. |

The existing Suisui harness evaluates scenarios. Document checks and run
retention live in `Evaluation/`. Accessibility checks and scenario definitions
remain in `App/SuisuiHarness.swift`. These checks cannot authorize execution.

### Independently buildable decisions

The [eight v1 contracts](../../contracts/README.md) describe resolved inputs
and outputs. Each directory under `Sources/SuisuiCore/Products/` uses only its
own generated records, `ProductWire.swift`, Swift and Foundation. It must compile
from those files alone. `ProductBoundaryTests` checks dependency direction,
and [the export and replacement procedure](products/packaging-v1.md) tests
each package outside this target.

These Swift files are the current embedded reference. Each product can
compare other languages and algorithms independently. A trial stays outside
the app and its package dependencies. The [selection record](products/language-selection.md)
separates wire compatibility, evidence for the decision itself and the cost
of crossing the host boundary. The five-file pin still applies to this
Swift snapshot. A foreign build requires its own provenance and acceptance
checks before the host can select it.

`ModelRouting/ProviderEligibility.swift` maps voice readiness to the same
filter used by `Products/model-router/RoutePolicy.swift`. The concrete
retrieval adapter lives with `Knowledge/HybridKnowledgeRetriever.swift`.
`App/MeetingReview.swift` composes the eight typed ports for a read-only
document preview and a separate audit. The host selects trusted local
implementations and owns document selection, revisions, consent, clocks and
receiver observations. `DocumentScopedAutomationRequest` checks the current
scope, revision and selected text again at handoff. The CLI process adapter
lives only in the development proof. No product independently writes the
ledger or authorizes external execution.

`App/MeetingReview+Workflow.swift` schedules opt-in, local reads in one scope.
The host pins the plan, document selection, report versions and budget inputs,
and increments the generation on edits or access changes. Independent reads
may run concurrently. A dependent read requires every declared predecessor to
finish with a verified outcome and an independent passing audit. A receipt can
block resending while another delivery of that operation remains unresolved.
See the [workflow decisions and tests](products/noodle-takt.md).

The [pinned product snapshots](../../contracts/products.lock.json) are imported
from the eight independent projects. The host checks the selected revision,
filters hidden edges before any graph adapter receives them, and never infers
non-delivery from an empty result. A pending attempt takes precedence over
document access. Loop timing, planner intent and the preflight decision converge
on a single scope, work and operation key. The preview does not schedule a retry.

For [historical comparisons](products/packaging-v1.md#research-integration),
the host rechecks current access to every projected edge and verifies the
scope, work ID and revision before reading and before returning either result.
Only the embedded graph shares preparation within a call. A registered adapter
receives two v1 requests with an additional access check between them. A failed
check or exchange discards both results. The host never opens a document in
this operation.

### Date semantics

Workload and schedule days use the supplied calendar. Planning uses a
Gregorian calendar in the supplied time zone. Portfolio deadlines, missed
work dates and stored completion history use UTC for bare dates. Weekly
completion history interprets bare dates in its local calendar. SQLite
timestamps with a time and no offset are UTC in both history views.
Daily and weekly notification schedulers use the configured time zone,
with ISO week numbering for the weekly delivery key.

## Task review selection

Work Management owns task eligibility, deadline classification and the
deterministic review order in `WorkManagement/TaskReviewCandidate.swift`.
The inputs are board tasks, a reference time, a calendar and a lookahead in
hours. The ordering uses the local day, priority, whole-second deadline and
task ID. Only high-priority work with a missing deadline can enter undated.
An invalid date never qualifies as a missing deadline.

Automation owns active-project filtering, cadence, cooldown, budgets and
approval. The planning request builder independently repeats task selection
before applying the cap and redacting the provider payload. A supplied
decision is never proof of eligibility or permission to execute.

## Known Exceptions

- `Sources/SuisuiApp/SuisuiApp.swift` remains the app scene composition root.
  Runtime construction lives in `Sources/SuisuiApp/Composition/*`, where SQLite
  stores, `UserDefaults` settings stores, Keychain-backed stores, OAuth
  services, EventKit clients, and Google Calendar runtime factories are allowed.
- Core presentation view-model exception: `Sources/SuisuiCore/App/ProjectBoard.swift`
  contains the `ObservableObject`/`@Published` presentation facade without
  importing SwiftUI. Value types, stores, pure policies, and feature
  implementations are separated under the owners listed above.
- SQLite ownership exception: Core may contain SQLite store implementations and
  app/runtime composition may instantiate them. The boundary violation is a
  SwiftUI feature view owning `SQLiteConnection`, `SQLite*Store`,
  `CoreMigrations`, or `migratedConnection()` directly.
- `Sources/SuisuiApp/Adapters/*` may import platform frameworks such as
  AVFoundation, EventKit, UserNotifications, and ServiceManagement because
  those files are adapter boundaries, not feature views.
- `Sources/SuisuiApp/Views/ProjectBoardView.swift`,
  `Sources/SuisuiApp/Views/ProjectBoardPlatformPresentation.swift`, and
  `Sources/SuisuiApp/Views/TerminalPanelView.swift` import AppKit for
  macOS-specific presentation/terminal bridging. New business logic, persistence,
  OAuth, network, or EventKit ownership must not be added there.
- The app target may link narrow runtime packages such as
  `SuisuiGoogleCalendarRuntime`, but optional connector targets such as
  `SuisuiExternalConnectors` must stay outside the app runtime unless a later PR
  explicitly documents and tests the link boundary.
- Core infrastructure files may contain SQLite, URLSession, filesystem, process,
  or Keychain implementations when they sit behind protocols such as
  `SecretStore`, `HTTPDataClient`, tool clients, stores, or runtime services.
- No broad file moves before boundary tests. Extraction PRs should move one
  domain at a time and prove behavior preservation with focused tests plus the
  release/security gates listed below.

## Boundary Tests

`ArchitectureBoundaryTests` pins the Phase 0 rules:

- Core sources do not import SwiftUI or AppKit.
- Core/runtime targets do not import UI or app-only platform frameworks.
- SwiftUI feature views do not directly construct SQLite or app secret stores
  outside `SuisuiApp.swift`.
- OAuth, network, Keychain, and EventKit runtime adapters stay out of
  `Sources/SuisuiApp/Views`.
- This document must continue to define domain ownership, dependency direction,
  and known exceptions.

## Refactoring Sequence

1. Phase 0: add this document and boundary tests only.
2. Phase 1: split Work Management from `ProjectBoard.swift` into board
   snapshots, store commands, pure scheduling policies, and feature-owned
   presentation implementations. These owners are now extracted; future
   changes should use them rather than grow the facade again.
3. Phase 2: keep Today, Schedule, Catch Up, Done, Inbox, Assistant Queue, and
   shared layout in their feature-owned view files while preserving stable
   accessibility identifiers and localization. The superseded
   `ProjectWorkflowViews.swift` owner has been removed.
4. Phase 3: extract app shell/runtime composition from `SuisuiApp.swift` into
   composition factories and settings runtime modules, keeping settings UX and
   Google Calendar readiness behavior unchanged.
5. Phase 4: normalize Automation and Approval so approval tokens, queue
   transitions, execution receipts, and audit redaction stay in one domain.
6. Phase 5: de-duplicate integration/runtime adapters for Google Calendar,
   EventKit, notifications, MCP, and provider secrets behind explicit ports.
7. Phase 6: consider target/package splits only after the boundaries are stable
   and every domain can be verified independently.

## Verification Required Per Extraction PR

- `swift test --filter ArchitectureBoundaryTests`
- `swift test --filter AppExperienceSourceTests`
- Relevant domain tests for the moved code
- `./script/check_security_regressions.sh`
- `git diff --check`

Behavior-preserving extraction PRs must also keep release evidence, smoke
scripts, accessibility identifiers, localization keys, VoiceOver/manual gates,
and approval-first execution flows stable unless the PR explicitly changes and
documents them.
