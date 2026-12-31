# Accessibility Identifier Guidelines

Status: Phase 14 source contract

Suisui uses accessibility identifiers as stable test and assistive-technology anchors. They are not user-facing copy, and they must stay predictable across localization, theme, and data changes.

## Naming Contract

Use the `screen-area-action` shape for static controls:

- `project-board-add-project`
- `project-header-add-task`
- `task-inspector-save`
- `settings-task-auto-execution-toggle`
- `settings-task-auto-execution-urgent-cooldown`

Use a dynamic suffix only when multiple peer elements are rendered from data:

- `sidebar-destination-<destination>`
- `project-sidebar-row-<projectID>`
- `workflow-task-row-<taskID>`
- `workflow-task-completion-<taskID>`
- `task-status-move-<status>-<taskID>`

The suffix must be a stable internal ID or enum raw value. Do not encode user-provided content, secrets, or filesystem paths in an accessibility identifier.

## Screen Prefixes

- `project-board`: top-level board, toolbar, sidebar, and shared project board actions, including the board-operation undo surfaces (`project-board-undo-command` Edit-menu item and the transient `project-board-undo-feedback` header status).
- `work-hub`: the Work list and its narrow-window menu (`work-hub-navigation`, `work-hub-compact-navigation`), including smart list rows (`work-hub-smart-list-row-<id>`) and the `work-hub-smart-list-new` creation affordance. The `<id>` suffix is the stable smart list ID (a preset ID or saved UUID), never the user-provided name. Fixed destinations use `work-destination-<destination>`.
- `project-task-flow`: the attention-ordered project view, its `project-task-flow-section-<kind>` headers, and `task-flow-open-details-<taskID>` buttons.
- `smart-list`: smart list editor sheet fields (`smart-list-name`, `smart-list-status-<status>`, `smart-list-priority-<priority>`, `smart-list-due-within-toggle`, `smart-list-due-within-stepper`, `smart-list-overdue-toggle`, `smart-list-search`, `smart-list-save`, `smart-list-cancel`) and the `smart-list-workflow` filtered task surface.
- `command-palette`: command palette overlay, its query input, and `command-palette-row-<itemID>` result rows. The content-match section uses the `command-palette-content-section` header plus `command-palette-fts-task-<id>` / `command-palette-fts-knowledge-<id>` rows, where `<id>` is the stable SQLite record ID, never user text.
- `project-header`: selected project header and project-scoped actions.
- `project-inspector`: project editing and destructive confirmation controls.
- `task-inspector`: task editing, automation review, execution, and destructive confirmation controls.
- `inline-task`: inline task creation fields and actions.
- `inbox`: inbox capture, classification, and undo controls.
- `today`: today planning, recommendation, and time-block controls. Grouped menus keep their member item identifiers: `today-draft-actions-menu` wraps the recommended-task draft actions (`today-daily-planning-draft-defer`/`-move-today`/`-split`), and `today-plan-menu` wraps the capture shortcuts (`today-common-chip-plan-tomorrow`/`-prepare-meeting`/`-draft-reply`).
- `settings`: settings tabs, fields, save controls, and task automation settings.
- `menu-bar`: menu bar quick capture, settings links, and the `menu-bar-open-work` summary tap target that opens the Project Board on Work with Today selected.
- `onboarding`: first-run welcome sheet steps, navigation, and completion controls, including the `onboarding-create-sample` sample-project button and its `onboarding-create-sample-error` failure message.

## Required for new interactive components

Every new button, menu item, input, picker, destructive confirmation, repeated row, and automation execution control needs:

- an accessibility identifier following the naming contract,
- an accessibility label or visible text that remains useful in VoiceOver,
- a help or hint when the action writes data, starts automation, or changes external state,
- a source or runtime test when the control is part of create, edit, delete, execution, settings, or release evidence workflows.

Prefer adding identifiers at the component boundary instead of wrapping parent containers. Container identifiers are useful for focus regions, but they do not replace identifiers on concrete controls that mutate state.
