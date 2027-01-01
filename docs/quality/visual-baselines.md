# Visual Baselines

Suisui uses visual baselines as semantic release evidence plus bounded raster comparison. macOS rendering, display scale, and font rasterization can differ between machines, so the gate keeps three separate checks: image health, raster diff, and a real runtime AX frame audit. None substitutes for another.

## Development and CI

Follow [the changed-component procedure](ui-done-criteria.md) for one local capture per edit. CI never requests pixels. The two locale jobs validate stored baselines and sidecars with `--validate-baselines`. This checks image health, text, dimensions and provenance metadata. A passing inventory makes no claim about the current app’s pixels or a live audit. Keep the aggregate check name for branch protection.

## Scope

The English source of truth is `docs/quality/visual-baseline-manifest.json`; the Japanese source of truth is `docs/quality/visual-baseline-manifest-ja.json`. Each locale has an independent screenshot, baseline, metadata, and AX receipt root so an otherwise valid capture cannot authenticate another locale's pixels.

macOS 26 Liquid Glass also samples the active display environment for native
toolbar and segmented controls. The release machine therefore uses the default
`local-display` profile, while GitHub Actions explicitly selects the audited
`apple-virtual-display` profile. The hosted manifests and roots are
`visual-baseline-manifest[-ja]-apple-virtual.json` and
`visual-baselines[-ja]-apple-virtual`. Profiles change only the authenticated
reference pixels: both keep the same `0.005` changed-pixel budget, `0.01` mean
absolute error budget, semantic image-health checks, and required live AX frame
audit. `script/check_ci_visual_gate.sh` accepts only these two named profiles;
it does not accept an arbitrary baseline path.

| Screen | Required Themes | Viewport | Evidence |
| --- | --- | --- | --- |
| Project Board | Light / Dark / System | 1024x676 | sidebar, task cards, project header, inspector |
| Inbox | Light / Dark / System | 1024x676 | inbox list and selected intake context |
| Today | Light / Dark / System | 1024x676 | due work, schedule blocks, recommended next step |
| Inbox Voice | Light / Dark | 1024x676 | voice capture metadata, transcript context, interpretation state |
| Projects Overview | Light / Dark | 1024x676 | portfolio cards, progress, risk, next due, selected summary |
| Schedule | Light / Dark | 1024x676 | schedule cockpit, unscheduled tasks, review-only calendar draft |
| Schedule Workload | Light / Dark | 1024x676 | daily workload counts, attention banner, selected day detail |
| Done | Light / Dark | 1024x676 | completion analytics, history, reopen affordance |
| Assistant Queue Waiting Review | Light / Dark | 1024x676 | compact Review destination, queue row, Approve, and More controls |
| Assistant Queue Approved | Light / Dark | 1024x676 | compact Review destination, approved row, Run, and More controls |
| Assistant Queue Failed | Light / Dark | 1024x676 | compact Review destination, failed row, and Retry recovery control |
| Settings Overview | Light / Dark / System | 1024x676 | overview navigation and account-free local state |
| Settings Integrations | Light / Dark | 1024x676 | Public Alpha Sync value and fail-closed safety boundary |
| Settings Appearance | Light / Dark / System | 1024x676 | theme picker and contrast controls |
| MCP Settings | Light / Dark / System | 1024x676 | registered MCP rows without secrets or machine-local paths |
| Voice Command | Light / Dark / System | 1024x676 | in-board command entry, local interpretation, approval boundary |

## Tolerances

The gate uses semantic tolerances:

- Minimum bytes, width, and height reject tiny or wrong-window captures.
- Luminance range and color bucket count reject black, blank, and low information images.
- Raster comparison decodes both PNGs into canonical RGBA and compares the complete raster without resizing. A pixel changes when its largest RGB channel delta exceeds `0.10` (delta / 255). The defaults permit a changed-pixel ratio of at most `0.005` and mean absolute RGB error of at most `0.01`.
- Pixel-perfect equality is not required, but a broad visual change fails. Identical images pass.
- Exact raster equality is allowed only between themes of the same screen. Two different screen IDs with identical decoded rasters fail closed because that usually means the capture never reached the intended tab, selection, or scroll position.
- A screen or theme may override raster thresholds only with a nonblank `reason` in the manifest, so a looser exception remains reviewable.
- AX frame checks remain required because image comparison alone cannot reliably prove controls are not overlapping.

For screens with `requiredVisibleTextLines`, the checker runs Vision in a fresh local process per image.
On macOS 27 a second request in the same process could fail immediately after a successful read.
Vision uses accurate recognition, the manifest locale and automatic language detection for mixed-language cards.
Language correction stays off. The parent checks every required phrase before comparison or baseline updates.
Worker errors and malformed replies block both modes. Neither mode retries or relaxes the text requirements.

The manifest's `baselineContext` fixes the registered baseline source commit, `normalRoute`, locale, timezone, and reference instant. Its `sourceCommit` identifies the evidence source used to approve the stored baselines. A new normal capture may come from a later evidence-source commit, so its receipt records the current full evidence-source commit independently instead of copying the manifest's older baseline commit. Evidence source means the latest committed change anywhere under `Sources`, in `Package.swift`, or in the canonical `script/capture_ui_evidence.sh` harness. The harness is included because its target markers and state transitions determine what each screenshot proves. Baseline sidecar metadata must match the full manifest context, appearance, and logical viewport. Logical viewport is the capture contract; it may differ from PNG raster dimensions, but current and baseline raster dimensions must exactly match each other.

When a repository uses squash merge, do not merge evidence-source changes and their final tracked evidence as one squash commit. Squashing rewrites the evidence source commit after the evidence was generated, which makes an otherwise valid baseline stale on `main`. Merge the source change first, then refresh the manifest, sidecar metadata, screenshot evidence, and other source-pinned release evidence in an evidence-only follow-up PR. That follow-up must not change `Sources`, `Package.swift`, or `script/capture_ui_evidence.sh`, so its own merge cannot move the evidence source commit again.

The main-window viewport is bounded to `1024x676`, the full visible frame available on the GitHub-hosted macOS GUI session used by the required visual lane. The 676-point frame preserves the product's 572-point minimum content area after the native titlebar and toolbar are included. This also makes compact-window layout behavior part of the canonical regression contract instead of approving a desktop-only viewport that CI cannot reproduce.

## AX audit receipt

For every screen/theme with `axFrameAudit` (or global `requiresAXFrameAudit`), the checker reads the default capture receipt at `.tmp/visual-ax-audit-receipt.json`. Use `--ax-audit-result <receipt.json>`, `SUISUI_AX_AUDIT_RESULT`, or the capture-side `SUISUI_VISUAL_AX_AUDIT_RESULT` to override it. The JSON receipt records `result`, the current product-source commit, route, actual configured runtime locale, timezone, reference instant, `createdAt`, and each screen's id, logical viewport, appearance, artifact, digest, actual window frame, target identifier, target frame, visible target frame, and status. The writer requires route, locale, timezone, and reference instant to match the manifest, but does not require the current receipt source commit to equal the registered baseline source commit during a normal comparison. The comparator independently validates those runtime fields and binds the receipt to the resolved current product-source commit. The receipt must be fresh, passed, complete, no more than 15 minutes old, and not more than 60 seconds in the future. `actualWindowFrame` must exactly equal the manifest viewport. At least one exact-ID AX target match must belong to the capture-owned PID, have a positive frame, and intersect the selected window and every ancestor scroll area by at least 44 points in each available dimension. SwiftUI may propagate one identifier to several generated AX elements; when that occurs, the audit deterministically records the candidate with the largest visible area. A fabricated, stale, screenshot-only, offscreen-target, or wrong-window receipt is a BLOCKER. The receipt is produced from successful live AX target/window capture, not a hand-authored JSON.

This receipt proves the intended capture landmark is materially visible; it is not a whole-screen sibling-overlap proof. Run `script/check_layout_stability_smoke.sh` for the separate overlap, clipping, and frame-jump gate.

## Historical full capture contract (inactive)

Do not run the historical full capture commands or the desktop probe. The following documents how existing evidence was produced. The exact full capture command is `script/capture_ui_evidence.sh`. A complete locale run contains 47 PNGs. English writes screenshots under `docs/release/evidence/ui-screenshots`, baselines under `docs/quality/visual-baselines`, and its live AX receipt under `.tmp/visual-ax-audit-receipt.json`. Japanese uses `docs/release/evidence/ui-screenshots-ja`, `docs/quality/visual-baselines-ja`, and a separate receipt such as `.tmp/visual-ax-audit-receipt-ja.json`. Set `SUISUI_VISUAL_AX_AUDIT_RESULT=/absolute/path/receipt.json` to override the receipt output. `SUISUI_VISUAL_BASELINE_VIEWPORT`, `SUISUI_SETTINGS_VISUAL_BASELINE_VIEWPORT`, `SUISUI_VOICE_COMMAND_VISUAL_BASELINE_VIEWPORT`, `SUISUI_UI_EVIDENCE_LOCALE=english|japanese`, `SUISUI_VISUAL_BASELINE_MANIFEST`, and `SUISUI_UI_EVIDENCE_TMPDIR` are the capture environment controls. The manifest override is accepted only when its repository-local regular file, locale, and artifact root match the requested capture. Any mode that can write screenshots invalidates the previous receipt before its first capture. A new receipt is generated only after all 47 PNGs pass image health checks; doctor, dry-run, and partial modes do not claim one.

Use the complete, separated environments:

```bash
SUISUI_UI_EVIDENCE_LOCALE=english \
SUISUI_VISUAL_BASELINE_MANIFEST="$PWD/docs/quality/visual-baseline-manifest.json" \
SUISUI_UI_EVIDENCE_DIR="$PWD/docs/release/evidence/ui-screenshots" \
SUISUI_VISUAL_AX_AUDIT_RESULT="$PWD/.tmp/visual-ax-audit-receipt.json" \
./script/capture_ui_evidence.sh

SUISUI_UI_EVIDENCE_LOCALE=japanese \
SUISUI_VISUAL_BASELINE_MANIFEST="$PWD/docs/quality/visual-baseline-manifest-ja.json" \
SUISUI_UI_EVIDENCE_DIR="$PWD/docs/release/evidence/ui-screenshots-ja" \
SUISUI_VISUAL_AX_AUDIT_RESULT="$PWD/.tmp/visual-ax-audit-receipt-ja.json" \
./script/capture_ui_evidence.sh
```

The capture harness builds `SuisuiVisualFixtureSeeder` and seeds the waiting-review, approved, and failed rows through the production Action Plan, state-machine, migration, and SQLite store APIs. The fixture tool has no credential input and accepts only a database inside the isolated evidence home. This keeps the visual setup deterministic without hand-authored approval JSON or direct Assistant Queue SQL.

Canonical baselines use reference instant `2026-07-10T12:00:00Z` in timezone `UTC`. The capture script derives shell `today`, `tomorrow`, and `yesterday` fixtures from that instant and injects the same capture-only clock into Suisui's Today, Schedule, Done, portfolio, and Smart List date-dependent UI. It also pins the product language, `AppleLanguages`, `AppleLocale`, and process `TZ`. These overrides are intentionally scoped to visual evidence environment keys; ordinary app launches leave them unset and continue to use the system clock, locale, and timezone.

Commit evidence-source changes before any full or partial capture. Mutating capture modes fail closed when `Sources`, `Package.swift`, or `script/capture_ui_evidence.sh` has staged, unstaged, or untracked changes, and there is no override. This keeps the receipt's full `sourceCommit` tied to the binary and harness that produced the PNGs. Doctor reports dirty source as a blocker; dry-run remains non-mutating and reports what a real capture would block.

Capture target validation runs before every product screenshot. The script waits for the destination-specific AX identifier and seeded screen text, such as `project-board-detail` plus `Launch Readiness` for Project Board or `voice-command-root` plus `Voice Command` for Voice Command, before it calls `screencapture`. This keeps a visually valid but semantically wrong screen, such as Today saved as Project Board, from becoming release evidence.

Screen variants on the same route must also produce distinct visible states. Inbox Voice scrolls to its voice intake detail, and Schedule scrolls to its own AX landmark. Schedule Workload preserves the deterministic initial top position without scrolling, audits `schedule-workload-attention-banner` as the exact AX target, and validates both attention-banner and day-detail markers. Settings Integrations opens the real Sync tab, and the three Assistant Queue captures scroll to stable rows whose production presentation exposes Approve, Run, or Retry. Adding a new same-route baseline requires an equally explicit state transition.

The capture script also records the Light/Dark/System visual baseline manifest path and viewport contract in generated evidence so reviewers know which product screens were targeted. The logical viewport describes the manifest contract and must equal `actualWindowFrame`; PNG raster dimensions may still differ because of display scale.

Secret input screens are excluded from the default visual baseline manifest. Only masked SecureField state may be captured if a future release needs a secret-entry screenshot. API keys and provider tokens are not read, written, logged, rendered, or captured unmasked.

## Release baseline update requirements (outside automatic CI)

Normal `script/check_visual_regression_smoke.sh` runs do not overwrite baselines. In other words, a default visual smoke run does not overwrite baselines. They require each baseline PNG and adjacent `.metadata.json`; on a raster failure they write `baseline.png`, `current.png`, `diff.png`, and `metrics.json` under `--artifact-dir/<screen>/<theme>/` (or `SUISUI_VISUAL_ARTIFACT_DIR`). Baseline files are never written in normal mode.

Baseline updates require an intentional command:

```bash
script/check_visual_regression_smoke.sh --update-baselines --allow-update
```

Use the explicit paired form `--update-baselines --allow-update`; `--update-baselines` by itself is rejected. Before an update, the manifest's registered baseline `sourceCommit` must be intentionally aligned with the current product-source commit recorded by the receipt. Update mode validates that alignment, every current image, and the AX receipt before staging all PNGs and metadata (`sourceCommit`, route, locale, timezone, reference instant, appearance, logical viewport, raster dimensions, and generation time), then atomically replaces the baseline directory. It never partially overwrites a baseline set.

Baseline update PRs must attach before/after artifact evidence and explain the product reason for the visual change. Do not use baseline updates to hide black screens, missing content, low contrast, AX frame overlap, or incorrect window captures.

### Issue #616 hosted baseline approval

The English and Japanese `apple-virtual-display` baselines now register product
source `affaaa06bea92ee9f389929d3d94c78746276b99`. The intended differences are the
Secretary / Schedule / Work sidebar, Settings utility placement, and the nested
Work chooser above the existing workflows. All 47 captures per locale were
visually reviewed and imported with `--update-baselines --allow-update` while
their original runtime AX receipts were still fresh. No receipt timestamps,
image-health requirements, or raster thresholds were changed.

[CI run 34136033593](https://github.com/albert-einshutoin/Suisui/actions/runs/34136033593)
contains the `ui-visual-en-US-34136033593-1` and
`ui-visual-ja-JP-34136033593-1` artifacts: `diff/<screen>/<theme>/` holds the old
baseline, current image, diff, and metrics; `current/` holds the captures and
their source-bound AX receipts. This approval updates only the hosted profile;
local-display reference pixels are not replaced with virtual-display captures.

### Access redesign hosted baseline approval

The English and Japanese `apple-virtual-display` baselines now register product
source `210e2aa298d2d90e49f8379b3a38005fcc29155f`. The intended differences are the
single Work destination menu, the Work badge count, the shorter Quick Actions list,
the added Flow project view, and the Inbox header no longer overlapping the
navigation divider. No receipt timestamps, image-health requirements, or raster
thresholds were changed.

[CI run 52941180901](https://github.com/albert-einshutoin/Suisui/actions/runs/52941180901)
contains the `ui-visual-en-US-52941180901-1` and
`ui-visual-ja-JP-52941180901-1` artifacts. All 47 committed PNGs per locale are
byte-identical to those captures.

- English was imported with `--update-baselines --allow-update` while its original
  runtime AX receipt was fresh.
- Japanese was imported outside the normal update command, with owner approval. On
  the importing Mac (macOS 27), Japanese text recognition read `project` as
  `prolect` and rejected `project-board` light; the previously approved baseline
  was misread the same way. A temporary, uncommitted copy of the checker also
  accepted English recognition for required text. Its other checks were unchanged
  and passed while the receipt was fresh. The repository checker is unmodified, and
  hosted CI remains the deciding comparison.

Known defect retained with owner approval: at the captured window size, Projects
overview, Schedule week, and AI settings are clipped at the right edge, and Projects
overview has excess space above its header. The previous English baselines show the
same layout. A matching raster result does not show that this layout is correct;
fix it separately and recapture these screens.
