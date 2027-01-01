# Suisui Design System — Calm Signal Desk

Status: living document. Tokens live in `Sources/SuisuiApp/Views/SuisuiDesignSystem.swift`; this page explains when to use them. New UI consumes tokens instead of hardcoding values.

Calm Signal Desk is Suisui's visual direction. The name "Suisui" means gliding through water, so the product looks like a calm surface: one pale canvas, white cards that float on it without borders, one blue for what you can act on, and large, plainly worded controls that someone who has never used a task manager can read and press.

## Principles

1. **One obvious next step.** Every screen has one filled button. Everything else is a quiet capsule or lives in a menu.
2. **Big enough to read, big enough to press.** Text people act on is 15 pt or larger. Full-size buttons are 36 pt tall, the main action 44 pt.
3. **Plain words.** Say what happens to the user's work, not what the system calls it. An icon without words is used only for the universally known ones (send, close, more, add).
4. **Shape follows width.** A screen changes shape when it gets narrow. It never clips, squeezes, or scrolls sideways. Widths live in [cockpit-layout.md](../architecture/cockpit-layout.md).
5. **Calm by default.** No borders, shadows, glass, gradients, or ornamental animation. A border appears only for the selected item or when the system asks for higher contrast.
6. **Colour has one meaning each.** Blue is "you can act on this" or "this is selected". Signal Amber is the assistant speaking. Red is late, destructive, or failed. Nothing else is tinted.
7. **Native where macOS is better.** Keep the native toolbar, menus, `Form`, and inspector roots unskinned so macOS continues to own selection, vibrancy, focus, and window behavior.

## Tokens

### Typography (`SuisuiTypography`)

| Token | Size | Use |
| --- | ---: | --- |
| `screenTitle` | 26 rounded, bold | The one title of a screen |
| `cardTitle` | 22 rounded | The single most important line on a screen, such as the next task |
| `sectionTitle` | 17 rounded | Heading of a card or group |
| `body` | 15 | Task titles, explanations, buttons |
| `metadata` | 13 | Supporting line under a title, small buttons |
| `compactLabel` | 12 | Dense calendar labels only. Nothing goes smaller |

All of them are semantic SwiftUI text styles.

### Colour (`SuisuiBrand`, `SuisuiSurface`, `SuisuiBorder`)

| Token | Use |
| --- | --- |
| `soloBlue` | Selection, links, icons |
| `soloFill` | Fill of the one primary button. Keeps white text readable in both appearances |
| `signalAmber` | Assistant guidance only |
| `canvas` | Behind every screen; never on a native container root |
| `groupedContent` | Cards, through `.soloCard()` |
| `control` | Quiet fill for controls and rows that sit on a card |
| `elevatedSelection` | Selected custom content where native selection is unavailable |
| `assistantSignal` | AI suggestions, through `.soloAssistantSignal()` |

Every colour is adaptive. Do not copy RGB values into views.

### Spacing and corners (`SuisuiSpacing`, `SuisuiRadius`)

`xs` 4, `sm` 8, `md` 12, `lg` 16, `xl` 24. Controls and rows use radius `control` 10, cards use `card` 16, buttons are capsules. Always pair with `style: .continuous`.

### Status tones (`SuisuiTone`)

| Tone | Colour | Meaning |
| --- | --- | --- |
| `neutral` | secondary | Informational counts and labels |
| `caution` | orange | A setting or connection needs the user |
| `attention` | Signal Amber | The assistant asks the user to look |
| `danger` | red | Late, destructive, or failed |
| `positive` | green | Confirmed ready |

Route every status colour through `SuisuiTone`. A raw status color is not allowed in views. Status always includes text or an icon, so meaning never depends on colour alone.

### Motion (`SuisuiMotion`)

Call `SuisuiMotion.animation(duration:reduceMotion:)` with `@Environment(\.accessibilityReduceMotion)`. Under Reduce Motion it returns `nil`; do not substitute a faster decorative animation.

## Components

Use these before writing a new one.

| Component | Use |
| --- | --- |
| `SuisuiScreenHeader` | Title, one plain sentence, and at most a few controls. The controls drop below the title when narrow |
| `SuisuiComposer` | The one field for adding and asking, in the same place at the bottom of every screen except Settings. Its two buttons never move; only the emphasis does. The place decides where a task goes. Hidden while the conversation, which has its own field, is open |
| `.suisuiPrimary` / `.suisuiSecondary` | The only two button shapes. Height follows `controlSize` |
| `SuisuiChoiceBar` | Switching between a few views or settings pages. Scrolls or wraps instead of truncating |
| `ProjectBoardTaskRow` | Every list of tasks: check, title, one supporting line. Pressing the row opens details |
| `TaskCompletionButton` | The only way a task is checked off |
| `OptionalDayPicker` | Any optional date. Nobody types a date format |
| `.soloCard()` | Groups related content. A card inside a card drops its own frame |
| `.soloAssistantSignal()` | Amber card for AI suggestions. Not a general warning card, and it does not replace native alerts |
| `.suisuiPageColumn(spansRail:fillsWindow:)` | Centers a screen and caps its line length. `fillsWindow` lets calendars and boards use the whole window, up to 1680 pt |
| `SuisuiStatusChip` | A count or state that must be noticed at a glance |

## Patterns

- **Moving around**: three places in the middle of the toolbar, one Back button at the left on deeper screens, one More menu at the right. No sidebar, and no second list of destinations.
- **Deciding**: what needs an answer comes to Today, one card at a time, with its answers on the card. Nobody has to go looking for it.
- **Adding**: one field at the bottom of the screen. ⌘N moves the cursor there from anywhere. No per-screen quick-add fields, and no form that is open before it is needed.
- **Empty states**: one sentence that says what to do next. An empty column or section that has nothing to say is hidden.
- **Errors**: an inline line with an icon, next to the thing that failed, naming the next step. No modal alert for a recoverable error.
- **Saving**: fields save in one visible bar that appears only while something is unsaved.
- **Deep features**: closed behind one plainly named row, such as "Developer Tools" at the end of a project's details.

## Writing

- User-facing text never uses internal jargon (harness, watcher, receipt digest, local-only, fail-closed, provider).
- Sentence case for labels and descriptions; title case for commands and window titles, as macOS does.
- Japanese uses everyday words: 「下書き」「確認待ち」「元に戻す」, not katakana or kanji terms for system states.
- Every static literal in `Text`/`Label`/`Button`/help/accessibility modifiers must have entries in both `en.lproj` and `ja.lproj` (enforced by `AppExperienceSourceTests`). The catalog key may stay as it is while its wording improves.

## Accessibility floor (per component)

- Identifier following `docs/quality/accessibility-identifiers.md` (`screen-area-action`).
- Label or visible text meaningful in VoiceOver; hint whenever the action writes data.
- Everything reachable by pointer is reachable by keyboard, with a visible focus ring.
- Borders appear when Increase Contrast is on.
- Decorative motion is disabled when Reduce Motion is active.
