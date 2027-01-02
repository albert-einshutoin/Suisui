# Accessibility Identifier Guidelines

Status: Phase 14 source contract

Suisui uses accessibility identifiers as stable test and assistive-technology anchors. They are not user-facing copy, and they must stay predictable across localization, theme, and data changes.

## Naming Contract

Use the `screen-area-action` shape for static controls:

- `project-board-add-project`
- `project-board-add-task`
- `task-inspector-save`
- `settings-notice`
- `settings-task-auto-execution-toggle`
- `settings-task-auto-execution-urgent-cooldown`

Use a dynamic suffix only when multiple peer elements are rendered from data:

- `place-<place>`
- `projects-portfolio-open-<projectID>`
- `workflow-task-row-<taskID>`
- `workflow-task-completion-<taskID>`
- `task-status-move-<status>-<taskID>`

The suffix must be a stable internal ID or enum raw value. Do not encode user-provided content, secrets, or filesystem paths in an accessibility identifier.

## Screen Prefixes

- `project-board`: top-level board, toolbar, and shared project board actions. `project-board-places` holds the three places, `project-board-back` appears only on a deeper screen, and `project-board-search`, `project-board-inspector-toggle`, and `project-board-more-menu` sit at the trailing edge. The More menu items are `project-board-open-<screen>` (`inbox`, `pendingActions`, `completed`, `automationActivity`), the project tools, and `project-board-open-settings`; they exist in the AX tree only while the menu is open. The prefix also covers the board-operation undo surfaces (`project-board-undo-command` Edit-menu item and the transient `project-board-undo-feedback` header status).
- `place`: the three always-visible places, `place-today`, `place-schedule`, and `place-projects`.
- `projects`: the Projects place. `projects-portfolio-overview` is the list, `projects-portfolio-open-<projectID>` opens a project, `projects-archived-<projectID>` restores one, and smart lists use `projects-smart-list-<id>` with the `projects-add-smart-list` creation button. The smart list `<id>` is the stable list ID (a preset ID or saved UUID), never the user-provided name.
- `conversation`: the panel that answers requests beside any place (`conversation-panel`, `conversation-close`). Its contents keep the `voice-conversation` prefix.
- `sidebar`: only the launch recovery window, which still uses a plain list (`sidebar-destination-<destination>`, `project-sidebar-row-<projectID>`).
- `assistant-queue`, `automation-activity`: Pending Actions and the activity history it opens (`assistant-queue-open-activity`; the way back is `project-board-back` in the toolbar).
- `done`: completed history, its row menus (`done-history-row-actions-<taskID>`), and the `done-insights` disclosure.
- `project-task-flow`: the attention-ordered project view, its `project-task-flow-section-<kind>` headers, and `task-flow-open-details-<taskID>` buttons.
- `composer`: the shared add field at the bottom of every desk. Today keeps `today-command-capture-field` / `today-command-add` and Inbox keeps `inbox-quick-add-title` / `inbox-quick-add-button` so existing automation still finds them; every other place uses `composer-field` / `composer-add`. `composer-ask` sends the same text to the assistant, and after an add `composer-do-today` / `composer-open-inbox` act on the new task.
- `smart-list`: smart list editor sheet fields (`smart-list-name`, `smart-list-status-<status>`, `smart-list-priority-<priority>`, `smart-list-due-within-toggle`, `smart-list-due-within-stepper`, `smart-list-overdue-toggle`, `smart-list-search`, `smart-list-save`, `smart-list-cancel`) and the `smart-list-workflow` filtered task surface.
- `command-palette`: command palette overlay, its query input, and `command-palette-row-<itemID>` result rows. The content-match section uses the `command-palette-content-section` header plus `command-palette-fts-task-<id>` / `command-palette-fts-knowledge-<id>` rows, where `<id>` is the stable SQLite record ID, never user text.
- `project-header`: selected project header and project-scoped actions.
- `project-inspector`: project editing and destructive confirmation controls.
- `task-inspector`: task editing, automation review, execution, and destructive confirmation controls.
- `inline-task`: inline task creation fields and actions.
- `inbox`: inbox capture, classification, and undo controls, including `inbox-action-move-to-project` and the `inbox-display-options` menu.
- `today`: today planning, recommendation, and time-block controls. `today-plan-summary` is the one next-action card and holds the focus timer (`today-focus-duration`, `today-focus-remaining`, `today-focus-pause`/`-resume`/`-end`). Grouped menus keep their member item identifiers: `today-daily-planning-actions-menu` wraps the draft actions (`today-daily-planning-draft-defer`/`-move-today`/`-split`) inside `today-planning-section`, and `today-secondary-actions-menu` wraps the capture shortcuts (`today-common-chip-plan-tomorrow`/`-prepare-meeting`/`-draft-reply`). `today-external-activity` appears only when an external change needs a decision. `today-decision-deck` asks about approvals, missed work, and unsorted notes one at a time (`today-deck-skip`, `today-deck-show-all`, `today-deck-undo`, `today-inbox-<answer>-<taskID>`), and `today-day-flow` lists the commitments of the day.
- `settings`: settings tabs, fields, save controls, and task automation settings.
- `menu-bar`: menu bar quick capture, settings links, `menu-bar-recent-project-<projectID>` rows, and the `menu-bar-open-work` summary tap target that opens Today on the Project Board.
- `onboarding`: first-run welcome sheet steps, navigation, and completion controls, including the `onboarding-create-sample` sample-project button and its `onboarding-create-sample-error` failure message.

## Required for new interactive components

Every new button, menu item, input, picker, destructive confirmation, repeated row, and automation execution control needs:

- an accessibility identifier following the naming contract,
- an accessibility label or visible text that remains useful in VoiceOver,
- a help or hint when the action writes data, starts automation, or changes external state,
- a source or runtime test when the control is part of create, edit, delete, execution, settings, or release evidence workflows.

Prefer adding identifiers at the component boundary instead of wrapping parent containers. Container identifiers are useful for focus regions, but they do not replace identifiers on concrete controls that mutate state.
