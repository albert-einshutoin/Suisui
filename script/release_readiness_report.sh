#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(/usr/bin/dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
unset \
  GIT_DIR \
  GIT_WORK_TREE \
  GIT_COMMON_DIR \
  GIT_INDEX_FILE \
  GIT_OBJECT_DIRECTORY \
  GIT_ALTERNATE_OBJECT_DIRECTORIES \
  GIT_SHALLOW_FILE \
  GIT_NAMESPACE \
  GIT_REPLACE_REF_BASE \
  GIT_CONFIG_PARAMETERS \
  GIT_CONFIG_COUNT \
  GIT_EXEC_PATH \
  GIT_EXTERNAL_DIFF \
  GIT_DIFF_OPTS
export GIT_NO_REPLACE_OBJECTS=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_NOSYSTEM=1
export PATH="$ROOT_DIR/ci/trusted-bin:$PATH"

if [[ -f "$ROOT_DIR/script/mcp_source_provenance.sh" ]]; then
  source "$ROOT_DIR/script/mcp_source_provenance.sh"
fi

release_git() {
  if declare -F mcp_git >/dev/null; then
    mcp_git "$@"
  else
    # Isolated report fixtures copy only this script; retain the same closed
    # environment there without trusting the caller's Git configuration.
    /usr/bin/env -i PATH=/usr/bin:/bin GIT_NO_REPLACE_OBJECTS=1 \
      /usr/bin/git \
      --work-tree="$ROOT_DIR" \
      -c core.bare=false \
      -c core.fsmonitor=false \
      -c core.ignoreStat=false \
      -c core.trustctime=true \
      -c core.checkStat=default \
      -c core.fileMode=true \
      -c core.abbrev=8 \
      -c core.hooksPath=/dev/null \
      "$@"
  fi
}

STRICT_PRODUCT_RESEARCH=0
CLASSIFY_ONLY=0
CLASSIFY_BLOCKING_COUNT=""
CLASSIFY_ADVISORY_COUNT=""

require_nonnegative_integer() {
  local label="$1"
  local value="$2"

  if [[ ! "$value" =~ ^[0-9]+$ ]]; then
    printf '%s must be a non-negative integer\n' "$label" >&2
    exit 64
  fi
}

classify_release_readiness_status() {
  local blocking_count="$1"
  local advisory_count="$2"
  local strict_product_research="$3"
  local effective_blocking_count="$blocking_count"

  # Product research is advisory for Public Alpha, but a dedicated product
  # review can explicitly promote it without weakening distribution gates.
  if [[ "$strict_product_research" -eq 1 ]]; then
    effective_blocking_count=$((effective_blocking_count + advisory_count))
  fi

  if [[ "$effective_blocking_count" -gt 0 ]]; then
    printf 'status=blocked\n'
    return 2
  fi
  if [[ "$advisory_count" -gt 0 ]]; then
    printf 'status=ready_with_advisories\n'
    return 0
  fi
  printf 'status=ready\n'
}

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --strict-product-research)
      STRICT_PRODUCT_RESEARCH=1
      shift
      ;;
    --classify-only)
      CLASSIFY_ONLY=1
      shift
      ;;
    --blocking-count)
      [[ "$#" -ge 2 ]] || {
        printf '%s requires a value\n' "$1" >&2
        exit 64
      }
      CLASSIFY_BLOCKING_COUNT="$2"
      shift 2
      ;;
    --advisory-count)
      [[ "$#" -ge 2 ]] || {
        printf '%s requires a value\n' "$1" >&2
        exit 64
      }
      CLASSIFY_ADVISORY_COUNT="$2"
      shift 2
      ;;
    *)
      printf 'Unknown argument: %s\n' "$1" >&2
      exit 64
      ;;
  esac
done

if [[ "$CLASSIFY_ONLY" -eq 1 ]]; then
  require_nonnegative_integer "--blocking-count" "$CLASSIFY_BLOCKING_COUNT"
  require_nonnegative_integer "--advisory-count" "$CLASSIFY_ADVISORY_COUNT"
  classify_release_readiness_status \
    "$CLASSIFY_BLOCKING_COUNT" \
    "$CLASSIFY_ADVISORY_COUNT" \
    "$STRICT_PRODUCT_RESEARCH"
  exit $?
fi

if [[ -n "$CLASSIFY_BLOCKING_COUNT" || -n "$CLASSIFY_ADVISORY_COUNT" ]]; then
  printf '%s\n' '--blocking-count and --advisory-count require --classify-only' >&2
  exit 64
fi

BLOCKER_COUNT=0
BLOCKER_MESSAGES=()
ADVISORY_COUNT=0
ADVISORY_MESSAGES=()
RELEASE_ENVIRONMENT_BLOCKER_MESSAGES=()
VOICEOVER_ACTION_BLOCKERS=()
COMPETITOR_ACTION_ADVISORIES=()
RELEASE_READINESS_SCHEMA_VERSION=1
APP_METADATA_FILE="$ROOT_DIR/packaging/app_metadata.env"
RELEASE_ACTIONS_FILE="${SUISUI_RELEASE_ACTIONS_FILE:-}"
RELEASE_STATUS_JSON_FILE="${SUISUI_RELEASE_STATUS_JSON_FILE:-}"
VOICEOVER_CLOSEOUT_ISSUE_URL="https://github.com/albert-einshutoin/suisui/issues/244"
COMPETITOR_CLOSEOUT_ISSUE_URL="https://github.com/albert-einshutoin/suisui/issues/245"
RELEASE_MACHINE_CLOSEOUT_ISSUE_URL="https://github.com/albert-einshutoin/suisui/issues/246"
AUTOMATED_PROOF_GATES="${SUISUI_AUTOMATED_PROOF_GATES:-0}"
AUTOMATED_PREFLIGHT_EVIDENCE_FILE="${SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE:-}"
AUTOMATED_PREFLIGHT_EVIDENCE_VALID=0
AUTOMATED_PREFLIGHT_EVIDENCE_PATH=""
AUTOMATED_PREFLIGHT_EVIDENCE_REASON=""
RELEASE_CI_PREFLIGHT="${SUISUI_RELEASE_CI_PREFLIGHT:-$AUTOMATED_PROOF_GATES}"
RELEASE_CI_PREFLIGHT_RELATIVE="scripts/ci.sh"
LOCAL_CRUD_SMOKE="${SUISUI_LOCAL_CRUD_SMOKE:-$AUTOMATED_PROOF_GATES}"
LOCAL_CRUD_SMOKE_RELATIVE="script/check_local_crud_smoke.sh"
RUNTIME_ACCESSIBLE_CRUD_SMOKE="${SUISUI_RUNTIME_ACCESSIBLE_CRUD_SMOKE:-$AUTOMATED_PROOF_GATES}"
RUNTIME_ACCESSIBLE_CRUD_SMOKE_RELATIVE="script/check_runtime_accessible_crud_smoke.sh"
LAYOUT_STABILITY_SMOKE="${SUISUI_LAYOUT_STABILITY_SMOKE:-0}"
LAYOUT_STABILITY_SMOKE_RELATIVE="script/check_layout_stability_smoke.sh"
RELEASE_XCODE_PREFLIGHT="${SUISUI_RELEASE_XCODE_PREFLIGHT:-$AUTOMATED_PROOF_GATES}"
XCODE_WORKSPACE_RELATIVE=".swiftpm/xcode/package.xcworkspace"
XCODE_SCHEME="${SUISUI_XCODE_SCHEME:-Suisui}"
XCODE_DESTINATION="${SUISUI_XCODE_DESTINATION:-platform=macOS}"
XCODE_CONFIGURATION="${SUISUI_XCODE_CONFIGURATION:-Debug}"
RELEASE_LAUNCH_PREFLIGHT="${SUISUI_RELEASE_LAUNCH_PREFLIGHT:-$AUTOMATED_PROOF_GATES}"
RELEASE_LAUNCH_PREFLIGHT_RELATIVE="script/build_and_run.sh"
MOCK_PATTERN="(?i:fake|mock|fixture|canned|stub|skeleton|fixme|not[[:space:]_-]*implemented|notimplemented|inmemory)|(?i:(^|[^[:alnum:]_])demo([^[:alnum:]_]|$))|(?i:(^|[[:space:]#/*_-])todo([[:space:]:;.,)_-]|$))|(^|[^[:alnum:]_])Static[A-Za-z0-9_]*|:memory:|fatalError|preconditionFailure"
UI_VISUAL_EVIDENCE_CONTRACTS=(
  "English|docs/release/evidence/ui-screenshots.md|docs/release/evidence/ui-screenshots/visual-baseline-capture-manifest.json|docs/quality/visual-baseline-manifest.json|docs/release/evidence/ui-screenshots|docs/quality/visual-baselines|en-US"
  "Japanese|docs/release/evidence/ui-screenshots-ja/ui-screenshots.md|docs/release/evidence/ui-screenshots-ja/visual-baseline-capture-manifest.json|docs/quality/visual-baseline-manifest-ja.json|docs/release/evidence/ui-screenshots-ja|docs/quality/visual-baselines-ja|ja-JP"
)
EXPECTED_UI_SCREENSHOT_COUNT=47
EXPECTED_UI_MAIN_VIEWPORT="1024x676"
EXPECTED_UI_SETTINGS_VIEWPORT="1024x676"
EXPECTED_UI_VOICE_COMMAND_VIEWPORT="1024x676"
UI_CRITICAL_SCREENSHOTS=(
  "inbox-voice-light.png"
  "inbox-voice-dark.png"
  "projects-overview-light.png"
  "projects-overview-dark.png"
  "schedule-light.png"
  "schedule-dark.png"
  "done-light.png"
  "done-dark.png"
  "settings-integrations-light.png"
  "settings-integrations-dark.png"
)
UI_SCREENSHOT_MIN_BYTES=30000
UI_SCREENSHOT_MIN_WIDTH=640
UI_SCREENSHOT_MIN_HEIGHT=420
VOICEOVER_EVIDENCE_RELATIVE="docs/release/evidence/accessibility-voiceover.md"
VOICEOVER_GENERATOR_MARKER="Generated by: script/create_voiceover_evidence.sh"
ACCESSIBILITY_PREFLIGHT_RELATIVE="script/check_accessibility_preflight.sh"
ACCESSIBILITY_RUNTIME_PREFLIGHT="${SUISUI_ACCESSIBILITY_RUNTIME_PREFLIGHT:-$AUTOMATED_PROOF_GATES}"
COMPETITOR_EVIDENCE_RELATIVE="docs/release/evidence/competitor-hands-on.md"
COMPETITOR_GENERATOR_MARKER="Generated by: script/create_competitor_hands_on_evidence.sh"
COMPETITOR_BENCHMARK_RELATIVE="docs/product/competitor-benchmark.md"
LOCAL_VOICE_EVIDENCE_RELATIVE="docs/release/evidence/local-voice-runtime.md"
LOCAL_VOICE_GENERATOR_MARKER="Generated by: script/check_local_voice_runtime_smoke.sh"
MCP_REVIEW_RELATIVE="docs/mcp-compliance.md"
MCP_EVIDENCE_RELATIVE="docs/release/evidence/mcp-inspector.md"
MCP_COMPLIANCE_RELATIVE="script/verify_mcp_compliance.sh"
QUALITY_STATUS_RELATIVE="script/quality_status_report.sh"
RUNTIME_SOURCE_DIRS=(
  "$ROOT_DIR/Sources/SuisuiCore"
  "$ROOT_DIR/Sources/SuisuiApp"
  "$ROOT_DIR/Sources/SuisuiCLI"
)
OPTIONAL_PRODUCT_SOURCE_DIRS=(
  "$ROOT_DIR/Sources/SuisuiExternalConnectors"
)
VOICEOVER_REQUIRED_MARKERS=(
  "Status: passed"
  "Project navigation"
  "Project board detail"
  "Open task"
  "Inline Task Composer"
  "Status controls"
  "Task inspector"
  "Inbox voice triage"
  "Today rail actions"
  "Save Changes"
  "Task content execution"
  "Delete Task confirmation"
  "No keyboard trap"
  "No unlabeled primary CRUD controls"
)
VOICEOVER_REQUIRED_CONTEXT_LABELS=(
  "macOS version"
  "App build"
  "Bundle identifier"
  "Source commit"
  "Checked by"
  "Check date"
  "Evidence source"
  "Accessibility environment"
  "Runtime AX smoke"
)
VOICEOVER_REQUIRED_NOTE_LABELS=(
  "Project navigation"
  "Project board detail"
  "Open task"
  "Inline Task Composer"
  "Status controls"
  "Task inspector"
  "Inbox voice triage"
  "Today rail actions"
  "Save Changes"
  "Task content execution"
  "Delete Task confirmation"
  "No keyboard trap"
  "No unlabeled primary CRUD controls"
)
COMPETITOR_REQUIRED_MARKERS=(
  "Status: passed"
  "Notion"
  "Todoist"
  "Linear"
  "Motion"
  "No external SaaS sync or team workflow was added"
  "Ship / Defer / Reject Delta"
)
COMPETITOR_REQUIRED_CONTEXT_LABELS=(
  "Checked by"
  "Check date"
  "Source commit"
  "Evidence source"
  "Environment"
  "Elapsed hands-on time"
  "Scope"
)
COMPETITOR_REQUIRED_NOTE_LABELS=(
  "Notion"
  "Todoist"
  "Linear"
  "Motion"
)
COMPETITOR_REQUIRED_DECISION_LABELS=(
  "Ship"
  "Defer"
  "Reject"
)
LOCAL_VOICE_REQUIRED_MARKERS=(
  "Status: passed"
  "STT transcript: passed"
  "TTS Japanese WAV: passed"
  "TTS English WAV: passed"
  "whisper.cpp tiny model SHA-256"
  "Kokoro model SHA-256"
  "No network download: passed"
  'Kokoro runtime adapter: `script/kokoro_tts_runtime.py`'
  "Offline env enforcement: passed"
  "No model binary committed or bundled: passed"
)
LOCAL_VOICE_REQUIRED_CONTEXT_LABELS=(
  "Source commit"
  "Generated at"
  "Evidence source"
  "No network download"
  "Kokoro runtime adapter"
  "Offline env enforcement"
  "No model binary committed or bundled"
  "Voice cache"
  "STT language"
  "STT expected transcript marker"
  "TTS languages"
  "Runtime artifacts"
)
MCP_EVIDENCE_REQUIRED_MARKERS=(
  "Generated:"
  "Inspector identity: @modelcontextprotocol/inspector@2.2.0"
  "Scope: validate the release MCP stdio fixture"
  'Implemented legacy baseline: `2025-11-25`'
  'Official stable latest: `2026-07-28`'
  "Official latest source: https://modelcontextprotocol.io/specification"
  "Official GitHub releases source: https://github.com/modelcontextprotocol/modelcontextprotocol/releases"
  "Official GitHub release assertion: GitHub marks 2026-07-28 as Latest stable release and 2026-07-28 RC as Pre-release."
  "Official versioning source: https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning"
  'Official versioning assertion: current stable protocol version is `2026-07-28`; `2025-11-25` is a legacy protocol revision.'
  "Official latest checked: 2026-07-31"
  "Implemented legacy source: https://modelcontextprotocol.io/specification/2025-11-25"
  "Current stable source: https://modelcontextprotocol.io/specification/2026-07-28"
  "Stable extension watchlist: Enterprise-Managed Authorization stable on 2026-06-18"
  "Enterprise-Managed Authorization source: https://blog.modelcontextprotocol.io/posts/enterprise-managed-auth/"
  "EMA remote authorization is not a Suisui public-alpha release target"
  "Historical RC source: https://blog.modelcontextprotocol.io/posts/2026-07-28-release-candidate/"
  "Historical RC assertion: GitHub marks 2026-07-28 RC as Pre-release; it is superseded by stable 2026-07-28."
  "Current stable changelog source: https://modelcontextprotocol.io/specification/2026-07-28/changelog"
  'Current stable changelog assertion: changes are listed since legacy `2025-11-25`; `2026-07-28` is the current stable release.'
  "Current stable support status: MCP 2026-07-28 is not implemented in Suisui public alpha."
  "Current stable 2026-07-28 removes initialize/notifications/initialized and protocol-level sessions"
  'per-request `_meta` protocolVersion/clientInfo/clientCapabilities'
  'Current stable `server/discover` is required'
  'Current stable tools/list cache hints `ttlMs` / `cacheScope` are not implemented'
  "not a full MCP host"
  "initialize -> tools/list -> tools/call"
  "MCP Inspector CLI tools/list"
  "MCP Inspector CLI tools/call"
  "Suisui local smoke success"
  "malformed-json"
  "mismatched-id"
  "invalid-schema"
  "timeout"
  "exit: 0"
)
MCP_REVIEW_REQUIRED_MARKERS=(
  "Last reviewed: 2026-07-31"
  'Implemented legacy baseline: `2025-11-25`'
  'Official stable latest: `2026-07-28`'
  "Official latest source: https://modelcontextprotocol.io/specification"
  "Official GitHub releases source: https://github.com/modelcontextprotocol/modelcontextprotocol/releases"
  "Official GitHub release assertion: GitHub marks 2026-07-28 as Latest stable release and 2026-07-28 RC as Pre-release."
  "Official versioning source: https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning"
  'Official versioning assertion: current stable protocol version is `2026-07-28`; `2025-11-25` is a legacy protocol revision.'
  "Official latest checked: 2026-07-31"
  "Stable extension watchlist: Enterprise-Managed Authorization stable on 2026-06-18"
  "Enterprise-Managed Authorization source: https://blog.modelcontextprotocol.io/posts/enterprise-managed-auth/"
  "EMA remote authorization is not a Suisui public-alpha release target"
  "Implemented legacy MCP specification 2025-11-25: https://modelcontextprotocol.io/specification/2025-11-25"
  "Current stable MCP specification 2026-07-28: https://modelcontextprotocol.io/specification/2026-07-28"
  "Current stable changelog: https://modelcontextprotocol.io/specification/2026-07-28/changelog"
  "Historical 2026-07-28 RC announcement: https://blog.modelcontextprotocol.io/posts/2026-07-28-release-candidate/"
  "Current stable discovery: https://modelcontextprotocol.io/specification/2026-07-28/server/discover"
  "Current stable 2026-07-28 removes initialize/notifications/initialized and protocol-level sessions"
  'per-request `_meta` protocolVersion/clientInfo/clientCapabilities'
  'Current stable `server/discover` is required'
  'Current stable tools/list cache hints `ttlMs` / `cacheScope` are not implemented'
  "Suisui does not send per-request protocol metadata"
  "server/discover"
  "will not claim current-stable or full-host compatibility"
  "not a full MCP host"
  "client-side stdio Tools"
)
AUTOMATED_PREFLIGHT_REQUIRED_GATES=(
  "Release CI"
  "Release launch performance smoke"
  "Real visual regression"
  "Local CRUD smoke"
  "Runtime accessible CRUD smoke"
  "Layout stability smoke"
  "Xcode build preflight"
  "Launch preflight"
  "Runtime accessibility preflight"
  "MCP compliance preflight"
)

if [[ -f "$APP_METADATA_FILE" ]]; then
  # shellcheck source=/dev/null
  source "$APP_METADATA_FILE"
fi

EXPECTED_VOICEOVER_BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:-}"
EXPECTED_VOICEOVER_APP_BUILD=""
if [[ -n "${MARKETING_VERSION:-}" && -n "${CURRENT_PROJECT_VERSION:-}" ]]; then
  EXPECTED_VOICEOVER_APP_BUILD="$MARKETING_VERSION ($CURRENT_PROJECT_VERSION)"
fi
EXPECTED_AUTOMATED_PREFLIGHT_APP_NAME="${APP_NAME:-Suisui}"
EXPECTED_AUTOMATED_PREFLIGHT_XCODE_WORKSPACE="$XCODE_WORKSPACE_RELATIVE"
EXPECTED_AUTOMATED_PREFLIGHT_XCODE_SCHEME="Suisui"
EXPECTED_AUTOMATED_PREFLIGHT_XCODE_CONFIGURATION="Debug"
EXPECTED_AUTOMATED_PREFLIGHT_XCODE_DESTINATION="platform=macOS"

section() {
  printf "\n== %s ==\n" "$1"
}

blocker() {
  BLOCKER_COUNT=$((BLOCKER_COUNT + 1))
  BLOCKER_MESSAGES+=("$1")
  printf "BLOCKER: %s\n" "$1"
}

advisory() {
  ADVISORY_COUNT=$((ADVISORY_COUNT + 1))
  ADVISORY_MESSAGES+=("$1")
  printf "ADVISORY: %s\n" "$1"
}

check_manual_unblocker_runbook_freshness() {
  local runbook="$ROOT_DIR/docs/release/manual-unblockers.md"
  local freshness_blockers=0
  local required_automated_evidence_bootstrap='SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE="$automated_evidence" ./script/check_automated_release_preflight.sh'
  local required_manual_only_boundary='Do not ask an LLM, automation, or a generated action summary to create passed evidence for manual VoiceOver, competitor hands-on, signing, notarization, Sparkle, Gatekeeper, clean install, or Launch at Login checks without the real pass.'

  if [[ ! -f "$runbook" ]]; then
    blocker "missing manual unblocker runbook: docs/release/manual-unblockers.md"
    return
  fi

  if grep -Eq 'automated-release-preflight-[[:xdigit:]]{7,}\.md' "$runbook"; then
    freshness_blockers=$((freshness_blockers + 1))
    blocker "manual unblocker runbook hardcodes automated preflight evidence; derive it from git rev-parse --short=8 HEAD"
  fi

  if grep -Eq 'Current release-candidate source commit: `[[:xdigit:]]{7,}`' "$runbook"; then
    freshness_blockers=$((freshness_blockers + 1))
    blocker "manual unblocker runbook hardcodes release-candidate source commit; use the latest action summary and generated helper paths"
  fi

  if grep -Eq 'pending-[[:xdigit:]]{7,}\.md' "$runbook"; then
    freshness_blockers=$((freshness_blockers + 1))
    blocker "manual unblocker runbook hardcodes generated pending helper paths; use <release-candidate-source-commit> placeholders"
  fi

  if ! grep -Fq "$required_automated_evidence_bootstrap" "$runbook"; then
    freshness_blockers=$((freshness_blockers + 1))
    blocker "manual unblocker runbook missing automated preflight evidence bootstrap"
  fi

  if ! grep -Fq "$required_manual_only_boundary" "$runbook"; then
    freshness_blockers=$((freshness_blockers + 1))
    blocker "manual unblocker runbook missing manual-only evidence boundary"
  fi

  if [[ "$freshness_blockers" -eq 0 ]]; then
    printf "OK: manual unblocker runbook avoids hardcoded release-candidate paths\n"
  fi
}

source_commit() {
  release_git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || printf "unknown"
}

ui_evidence_source_commit() {
  local commit
  commit="$(
    release_git -C "$ROOT_DIR" log -1 --format=%h -- \
      Sources \
      Package.swift \
      script/capture_ui_evidence.sh 2>/dev/null || true
  )"
  if [[ -n "$commit" ]]; then
    printf "%s" "$commit"
  else
    source_commit
  fi
}

ui_evidence_source_commit_full() {
  local commit
  # The capture harness defines the visible state and audit landmarks, so its
  # latest committed change must invalidate both locales just like app source.
  commit="$(
    release_git -C "$ROOT_DIR" log -1 --format=%H -- \
      Sources \
      Package.swift \
      script/capture_ui_evidence.sh 2>/dev/null || true
  )"
  if [[ -n "$commit" ]]; then
    printf "%s" "$commit"
  else
    release_git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || printf "unknown"
  fi
}

mcp_evidence_source_commit() {
  local source_ref="${SUISUI_MCP_SOURCE_REF:-HEAD}"

  # Production checkouts share the verifier's fail-closed provenance resolver.
  # Isolated report fixtures intentionally copy only this script; their fallback
  # keeps the historical HEAD behavior when no ref is requested, but a requested
  # ref must resolve and is compared as-is so an unknown ref can never pass.
  if ! declare -F mcp_evidence_source_commit_for_ref >/dev/null; then
    if [[ -z "${SUISUI_MCP_SOURCE_REF:-}" ]]; then
      source_commit
    else
      release_git -C "$ROOT_DIR" rev-parse --quiet --verify --short \
        --end-of-options "${SUISUI_MCP_SOURCE_REF}^{commit}" 2>/dev/null || printf "unknown"
    fi
  elif ! mcp_evidence_source_commit_for_ref "$ROOT_DIR" "$source_ref"; then
    printf "unknown"
  fi
}

mcp_evidence_source_content() {
  local source_ref="${SUISUI_MCP_SOURCE_REF:-HEAD}"

  # Isolated report fixtures copy only this script, so they cannot compute the
  # content digest ("unavailable"). Production checkouts always have the shared
  # helper; there an unresolvable ref or unhashable source is "unknown", which
  # callers must treat as a blocker rather than skip.
  if ! declare -F mcp_evidence_source_content_for_ref >/dev/null; then
    printf "unavailable"
  elif ! mcp_evidence_source_content_for_ref "$ROOT_DIR" "$source_ref"; then
    printf "unknown"
  fi
}

manual_release_evidence_source_commit() {
  local commit
  # Manual evidence is committed after the review pass, so HEAD would make the
  # evidence invalidate itself. Bind it to the runtime/app metadata paths that
  # define the release candidate while still failing closed on product changes.
  commit="$(
    release_git -C "$ROOT_DIR" log -1 --format=%h -- \
      Sources/SuisuiApp \
      Sources/SuisuiCore \
      Sources/SuisuiCLI \
      Sources/SuisuiExternalConnectors \
      Package.swift \
      packaging/app_metadata.env 2>/dev/null || true
  )"
  if [[ -n "$commit" ]]; then
    printf "%s" "$commit"
  else
    source_commit
  fi
}

local_voice_evidence_source_commit() {
  local commit
  # Match the smoke script's scoped source hash so release docs can change
  # without invalidating otherwise-current STT/TTS runtime evidence.
  commit="$(
    release_git -C "$ROOT_DIR" log -1 --format=%h -- \
      Sources/SuisuiCore/Voice \
      Sources/SuisuiCore/App/AppSettings.swift \
      Sources/SuisuiCore/App/AppSettingsModel.swift \
      Sources/SuisuiCore/App/DailyPlanningReviewReadout.swift \
      Sources/SuisuiApp \
      Package.swift \
      packaging/app_metadata.env \
      script/kokoro_tts_runtime.py \
      script/check_local_voice_runtime_smoke.sh \
      docs/voice-models.md 2>/dev/null || true
  )"
  if [[ -n "$commit" ]]; then
    printf "%s" "$commit"
  else
    source_commit
  fi
}

markdown_context_value() {
  local file_path="$1"
  local context_label="$2"
  awk -v label="$context_label" '
    index($0, "- " label ":") == 1 {
      value = $0
      sub("^- " label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    index($0, label ":") == 1 {
      value = $0
      sub("^" label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$file_path" || true
}

normalize_markdown_context_value() {
  local context_value="$1"
  context_value="${context_value//\`/}"
  printf '%s' "$context_value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

tracked_source_tree_status() {
  local index_flags tracked_changes

  if ! release_git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf "unavailable"
    return 0
  fi

  if ! index_flags="$(release_git -C "$ROOT_DIR" ls-files -v -- . 2>/dev/null)"; then
    printf "unavailable"
    return 0
  fi
  if grep -Eq '^[a-zS] ' <<<"$index_flags"; then
    printf "dirty"
    return 0
  fi

  if ! tracked_changes="$(release_git -C "$ROOT_DIR" status --porcelain --untracked-files=no 2>/dev/null)"; then
    printf "unavailable"
    return 0
  fi
  if [[ -n "$tracked_changes" ]]; then
    printf "dirty"
  else
    printf "clean"
  fi
}

release_artifact_identity() {
  printf '%s %s (%s) [%s]' \
    "${APP_NAME:-Suisui}" \
    "${MARKETING_VERSION:-unknown-version}" \
    "${CURRENT_PROJECT_VERSION:-unknown-build}" \
    "${BUNDLE_IDENTIFIER:-unknown-bundle}"
}

json_escape() {
  local value="$1"

  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  value="${value//$'\n'/\\n}"
  value="${value//$'\r'/\\r}"
  value="${value//$'\t'/\\t}"
  printf '%s' "$value"
}

write_release_status_json() {
  local status="$1"
  local json_path="$RELEASE_STATUS_JSON_FILE"
  local temporary_path
  local index
  local advisory_message
  local effective_blocking_failures=()
  local manual_external_requirements=()

  if [[ -z "$json_path" ]]; then
    return 0
  fi
  if [[ "$json_path" != /* ]]; then
    json_path="$ROOT_DIR/$json_path"
  fi

  mkdir -p "$(dirname "$json_path")"
  temporary_path="${json_path}.tmp.$$"
  if [[ "${#BLOCKER_MESSAGES[@]}" -gt 0 ]]; then
    effective_blocking_failures=("${BLOCKER_MESSAGES[@]}")
  fi
  if [[ "${#VOICEOVER_ACTION_BLOCKERS[@]}" -gt 0 ]]; then
    manual_external_requirements+=("${VOICEOVER_ACTION_BLOCKERS[@]}")
  fi
  if [[ "${#COMPETITOR_ACTION_ADVISORIES[@]}" -gt 0 ]]; then
    manual_external_requirements+=("${COMPETITOR_ACTION_ADVISORIES[@]}")
  fi
  if [[ "${#RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}" -gt 0 ]]; then
    manual_external_requirements+=("${RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}")
  fi
  if [[ "$STRICT_PRODUCT_RESEARCH" -eq 1 && "${#ADVISORY_MESSAGES[@]}" -gt 0 ]]; then
    for advisory_message in "${ADVISORY_MESSAGES[@]}"; do
      effective_blocking_failures+=("strict product research: $advisory_message")
    done
  fi
  {
    printf '{\n'
    printf '  "schemaVersion": %d,\n' "$RELEASE_READINESS_SCHEMA_VERSION"
    printf '  "status": "%s",\n' "$(json_escape "$status")"
    printf '  "strictProductResearch": %s,\n' "$([[ "$STRICT_PRODUCT_RESEARCH" -eq 1 ]] && printf true || printf false)"
    printf '  "sourceCommit": "%s",\n' "$(json_escape "$(source_commit)")"
    printf '  "releaseCandidateSourceCommit": "%s",\n' "$(json_escape "$(manual_release_evidence_source_commit)")"
    printf '  "artifactIdentity": "%s",\n' "$(json_escape "$(release_artifact_identity)")"
    printf '  "blockingFailures": ['
    for ((index = 0; index < ${#effective_blocking_failures[@]}; index += 1)); do
      [[ "$index" -eq 0 ]] || printf ','
      printf '\n    "%s"' "$(json_escape "${effective_blocking_failures[$index]}")"
    done
    [[ "${#effective_blocking_failures[@]}" -eq 0 ]] || printf '\n  '
    printf '],\n'
    printf '  "advisories": ['
    for ((index = 0; index < ${#ADVISORY_MESSAGES[@]}; index += 1)); do
      [[ "$index" -eq 0 ]] || printf ','
      printf '\n    "%s"' "$(json_escape "${ADVISORY_MESSAGES[$index]}")"
    done
    [[ "${#ADVISORY_MESSAGES[@]}" -eq 0 ]] || printf '\n  '
    printf '],\n'
    printf '  "manualExternalRequirements": ['
    for ((index = 0; index < ${#manual_external_requirements[@]}; index += 1)); do
      [[ "$index" -eq 0 ]] || printf ','
      printf '\n    "%s"' "$(json_escape "${manual_external_requirements[$index]}")"
    done
    [[ "${#manual_external_requirements[@]}" -eq 0 ]] || printf '\n  '
    printf ']\n'
    printf '}\n'
  } >"$temporary_path"
  mv "$temporary_path" "$json_path"

  printf "Release status JSON written to %s\n" "${json_path#"$ROOT_DIR/"}"
}

automated_preflight_default_relative_path() {
  local commit
  commit="$(source_commit)"
  if [[ -z "$commit" || "$commit" == "unknown" ]]; then
    printf ".tmp/automated-release-preflight.md"
  else
    printf ".tmp/automated-release-preflight-%s.md" "$commit"
  fi
}

automated_preflight_default_evidence_path() {
  printf "%s/%s" "$ROOT_DIR" "$(automated_preflight_default_relative_path)"
}

blocker_bucket_for_message() {
  local message="$1"

  case "$message" in
    *"automated preflight"*|*"release CI preflight"*|*"local CRUD smoke"*|*"runtime accessible CRUD smoke"*|*"release Xcode preflight"*|*"release launch preflight"*|*"accessibility runtime preflight"*|*"UI screenshot"*|*"MCP compliance"*)
      printf "Automated Proof Gates"
      ;;
    *"local voice runtime"*)
      printf "Automated Proof Gates"
      ;;
    *"VoiceOver"*|*"accessibility"*)
      printf "Manual VoiceOver"
      ;;
    *"Competitor"*|*"competitor"*|*"benchmark"*)
      printf "Competitor Hands-On"
      ;;
    *"phase checklist"*)
      printf "Phase Checklist"
      ;;
    *"release environment"*|*"signing"*|*"notarization"*|*"notarized"*|*"Sparkle"*|*"Gatekeeper"*)
      printf "Release Machine"
      ;;
    *)
      printf "Other"
      ;;
  esac
}

write_blocker_bucket_line() {
  local label="$1"
  local count="$2"
  local marker="x"

  if [[ "$count" -gt 0 ]]; then
    marker=" "
  fi

  printf -- "- [%s] %s: %d blocker group(s)\n" "$marker" "$label" "$count"
}

nonempty_line_count() {
  local value="$1"

  awk 'NF { count += 1 } END { print count + 0 }' <<<"$value"
}

blocker_bucket_count() {
  local expected_bucket="$1"
  local count=0
  local blocker_message
  local blocker_bucket

  for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
    blocker_bucket="$(blocker_bucket_for_message "$blocker_message")"
    if [[ "$blocker_bucket" == "$expected_bucket" ]]; then
      ((count += 1))
    fi
  done

  printf "%d" "$count"
}

advisory_bucket_count() {
  local expected_bucket="$1"
  local count=0
  local advisory_message
  local advisory_bucket

  for advisory_message in "${ADVISORY_MESSAGES[@]}"; do
    advisory_bucket="$(blocker_bucket_for_message "$advisory_message")"
    if [[ "$advisory_bucket" == "$expected_bucket" ]]; then
      ((count += 1))
    fi
  done

  printf "%d" "$count"
}

write_operator_priority_queue_line() {
  local label="$1"
  local count="$2"
  local next_action="$3"
  local detail="${4:-}"

  if [[ "$count" -gt 0 ]]; then
    printf -- "- [ ] %s clears up to %d blocker group(s)" "$label" "$count"
    if [[ -n "$detail" ]]; then
      printf " and %s" "$detail"
    fi
    printf ". Next: %s\n" "$next_action"
  else
    printf -- "- [x] %s has no active blocker groups in this report run.\n" "$label"
  fi
}

manual_helper_relative_is_current() {
  local relative_path="$1"
  local expected_commit="$2"
  local helper_path="$ROOT_DIR/$relative_path"

  [[ -f "$helper_path" ]] &&
    manual_helper_contains_current_source_commit "$helper_path" "$expected_commit"
}

voiceover_review_helpers_are_current() {
  local expected_commit
  expected_commit="$(manual_release_evidence_source_commit)"

  manual_helper_relative_is_current ".tmp/voiceover-review/accessibility-voiceover-pending-$expected_commit.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/voiceover-review/launch.env" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/voiceover-review/voiceover-worksheet.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/voiceover-review/create-evidence-command.sh" "$expected_commit"
}

competitor_hands_on_helpers_are_current() {
  local expected_commit
  expected_commit="$(manual_release_evidence_source_commit)"

  manual_helper_relative_is_current ".tmp/competitor-hands-on/competitor-hands-on-pending-$expected_commit.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/competitor-hands-on/competitor-benchmark-pending-$expected_commit.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/competitor-hands-on/hands-on-worksheet.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/competitor-hands-on/create-evidence-command.sh" "$expected_commit"
}

release_machine_helpers_are_current() {
  local expected_commit
  expected_commit="$(source_commit)"

  manual_helper_relative_is_current ".tmp/release-machine/release-machine-worksheet.md" "$expected_commit" &&
    manual_helper_relative_is_current ".tmp/release-machine/create-release-evidence-command.sh" "$expected_commit"
}

voiceover_priority_next_action() {
  if voiceover_review_helpers_are_current; then
    printf 'fill `.tmp/voiceover-review/voiceover-worksheet.md` during the manual pass, run generated `.tmp/voiceover-review/create-evidence-command.sh` validate-only first, then rerun readiness. Track closeout in %s.' "$VOICEOVER_CLOSEOUT_ISSUE_URL"
  else
    printf 'run `./script/prepare_release_manual_helpers.sh`, fill `.tmp/voiceover-review/voiceover-worksheet.md`, run generated `.tmp/voiceover-review/create-evidence-command.sh` validate-only first, then rerun readiness. Track closeout in %s.' "$VOICEOVER_CLOSEOUT_ISSUE_URL"
  fi
}

competitor_priority_next_action() {
  if competitor_hands_on_helpers_are_current; then
    printf 'fill `.tmp/competitor-hands-on/hands-on-worksheet.md` and `.tmp/competitor-hands-on/competitor-benchmark-pending-%s.md` during the 2-4h pass, complete generated `.tmp/competitor-hands-on/create-evidence-command.sh`, run its validate-only path first, then rerun readiness. Track closeout in %s.' "$(manual_release_evidence_source_commit)" "$COMPETITOR_CLOSEOUT_ISSUE_URL"
  else
    printf 'run `./script/prepare_release_manual_helpers.sh`, fill `.tmp/competitor-hands-on/hands-on-worksheet.md`, complete `.tmp/competitor-hands-on/create-evidence-command.sh`, then rerun readiness. Track closeout in %s.' "$COMPETITOR_CLOSEOUT_ISSUE_URL"
  fi
}

release_machine_priority_next_action() {
  if release_machine_helpers_are_current; then
    printf 'fill `.tmp/release-machine/release-machine-worksheet.md` after signing/notarization/Sparkle/Gatekeeper checks, complete generated `.tmp/release-machine/create-release-evidence-command.sh`, run its validate-only path first, then rerun readiness. Track closeout in %s.' "$RELEASE_MACHINE_CLOSEOUT_ISSUE_URL"
  else
    printf 'run `./script/prepare_release_machine_evidence.sh`, complete signing/notarization/Sparkle/Gatekeeper evidence, then rerun readiness. Track closeout in %s.' "$RELEASE_MACHINE_CLOSEOUT_ISSUE_URL"
  fi
}

write_operator_priority_queue() {
  local voiceover_count
  local competitor_count
  local release_machine_count
  local phase_count
  local release_environment_item_count
  local phase_manual_item_count

  voiceover_count="$(blocker_bucket_count "Manual VoiceOver")"
  competitor_count="$(advisory_bucket_count "Competitor Hands-On")"
  release_machine_count="$(blocker_bucket_count "Release Machine")"
  phase_count="$(blocker_bucket_count "Phase Checklist")"
  release_environment_item_count="${#RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}"
  phase_manual_item_count="$(nonempty_line_count "$phase_manual_unchecked")"

  printf "## Operator Priority Queue\n"
  write_operator_priority_queue_line \
    "VoiceOver manual pass" \
    "$voiceover_count" \
    "$(voiceover_priority_next_action)"
  if [[ "$competitor_count" -gt 0 ]]; then
    printf -- "- [ ] Competitor hands-on pass has %d advisory group(s). Next: %s\n" \
      "$competitor_count" \
      "$(competitor_priority_next_action)"
  else
    printf -- "- [x] Competitor hands-on pass has no active advisories in this report run.\n"
  fi
  write_operator_priority_queue_line \
    "Release-machine runbook" \
    "$release_machine_count" \
    "$(release_machine_priority_next_action)" \
    "covers ${release_environment_item_count} release environment blocker item(s)"

  if [[ "$phase_count" -gt 0 ]]; then
    if [[ "$phase_manual_item_count" -gt 0 ]]; then
      printf -- "- [ ] Phase checklist routing tracks %d unchecked manual/release phase item(s); linked evidence blockers control release readiness while implementation or unmapped checklist items stay in Phase Checklist.\n" "$phase_manual_item_count"
      if phase_manual_unchecked_has_login_item_gate; then
        printf -- "- [ ] Login Item manual check is part of Phase checklist routing. Next: use the signed release app, complete \`--login-item-toggle\` in \`.tmp/release-machine/release-machine-worksheet.md\` and \`.tmp/release-machine/create-release-evidence-command.sh\`, then rerun readiness.\n"
      fi
    else
      printf -- "- [ ] Phase checklist has active implementation or unmapped manual review blocker group(s). Next: complete the listed Phase Checklist items, then rerun readiness.\n"
    fi
  elif [[ "$phase_manual_item_count" -gt 0 ]]; then
    printf -- "- [x] Phase checklist manual gates are routed to evidence lanes; linked evidence blockers control release readiness.\n"
    if phase_manual_unchecked_has_login_item_gate; then
      printf -- "- [ ] Login Item manual check is part of Phase checklist routing. Next: use the signed release app, complete \`--login-item-toggle\` in \`.tmp/release-machine/release-machine-worksheet.md\` and \`.tmp/release-machine/create-release-evidence-command.sh\`, then rerun readiness.\n"
    fi
  else
    printf -- "- [x] Phase checklist has no active blocker groups in this report run.\n"
  fi
  printf "\n"
}

write_blocker_bucket_summary() {
  local automated_count=0
  local voiceover_count=0
  local release_machine_count=0
  local phase_count=0
  local other_count=0
  local blocker_message
  local blocker_bucket

  for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
    blocker_bucket="$(blocker_bucket_for_message "$blocker_message")"
    case "$blocker_bucket" in
      "Automated Proof Gates")
        ((automated_count += 1))
        ;;
      "Manual VoiceOver")
        ((voiceover_count += 1))
        ;;
      "Release Machine")
        ((release_machine_count += 1))
        ;;
      "Phase Checklist")
        ((phase_count += 1))
        ;;
      *)
        ((other_count += 1))
        ;;
    esac
  done

  printf "## Blocker Buckets\n"
  write_blocker_bucket_line "Automated Proof Gates" "$automated_count"
  write_blocker_bucket_line "Manual VoiceOver" "$voiceover_count"
  write_blocker_bucket_line "Release Machine" "$release_machine_count"
  write_blocker_bucket_line "Phase Checklist" "$phase_count"
  write_blocker_bucket_line "Other" "$other_count"
  printf "\n"
}

has_runtime_product_source_blocker() {
  local blocker_message

  for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
    case "$blocker_message" in
      *"runtime mock/fake/fixture scan failed"*|*"missing runtime source directory"*)
        return 0
        ;;
    esac
  done

  return 1
}

has_local_product_gate_blocker() {
  local blocker_message

  for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
    case "$blocker_message" in
      *"automated preflight"*|\
      *"release CI preflight"*|\
      *"local CRUD smoke"*|\
      *"runtime accessible CRUD smoke"*|\
      *"layout stability smoke"*|\
      *"release Xcode preflight"*|\
      *"release launch preflight"*|\
      *"accessibility runtime preflight"*|\
      *"MCP compliance"*)
        return 0
        ;;
    esac
  done

  return 1
}

write_local_product_gate_status() {
  printf "## Local Product Gate Status\n"
  if automated_preflight_evidence_covers "Release CI" &&
    ! has_local_product_gate_blocker &&
    ! has_runtime_product_source_blocker; then
    printf -- "- [x] Local product gates are green for this source commit.\n"
    printf -- "- [x] Runtime/product source scan has no mock/fake/fixture/demo markers in Suisui app, CLI, core, or connector targets.\n"
    printf -- "- [x] MCP compliance, SQLite data CRUD, visible-app accessible CRUD, Xcode build, launch, and runtime AX proof are covered by accepted automated preflight evidence.\n"
    printf -- "- [ ] Remaining blocking gates are manual VoiceOver and release-machine signing/notarization/Sparkle/Gatekeeper evidence; competitor hands-on remains a Product Research advisory.\n"
  else
    printf -- "- [ ] Local product gates are not fully proven for this source commit.\n"
    if ! automated_preflight_evidence_covers "Release CI"; then
      printf -- "- [ ] Automated preflight evidence is missing or invalid; run \`script/check_automated_release_preflight.sh\` on a clean tracked source tree.\n"
    fi
    if has_local_product_gate_blocker; then
      printf -- "- [ ] One or more local proof gates still has blocker groups; inspect Current Blocker Groups before claiming MCP/data/CRUD readiness.\n"
    fi
    if has_runtime_product_source_blocker; then
      printf -- "- [ ] Runtime source scan still has product-source blockers; remove runtime mock/fake/fixture/demo paths before release.\n"
    fi
  fi
  printf "\n"
}

failure_reproduction_command() {
  local blocker_message="$1"

  case "$blocker_message" in
    *"release CI preflight"*)
      printf 'SUISUI_RELEASE_CI_PREFLIGHT=1 ./script/release_readiness_report.sh'
      ;;
    *"local CRUD smoke"*)
      printf './script/check_local_crud_smoke.sh'
      ;;
    *"runtime accessible CRUD smoke"*)
      printf './script/check_runtime_accessible_crud_smoke.sh'
      ;;
    *"layout stability smoke"*)
      printf 'SUISUI_LAYOUT_STABILITY_SMOKE=1 ./script/release_readiness_report.sh'
      ;;
    *"release Xcode preflight"*)
      printf 'SUISUI_RELEASE_XCODE_PREFLIGHT=1 ./script/release_readiness_report.sh'
      ;;
    *"release launch preflight"*)
      printf 'SUISUI_RELEASE_LAUNCH_PREFLIGHT=1 ./script/release_readiness_report.sh'
      ;;
    *"accessibility runtime preflight"*)
      printf 'SUISUI_ACCESSIBILITY_RUNTIME_PREFLIGHT=1 ./script/release_readiness_report.sh'
      ;;
    *"MCP compliance"*)
      printf './script/verify_mcp_compliance.sh'
      ;;
    *"local voice runtime"*)
      printf 'SUISUI_LOCAL_VOICE_EVIDENCE_FILE=docs/release/evidence/local-voice-runtime.md SUISUI_STT_EXPECTED_TRANSCRIPT_CONTAINS="<expected words>" ./script/check_local_voice_runtime_smoke.sh'
      ;;
    *"release environment preflight"*)
      printf './script/verify_release_environment.sh'
      ;;
    *)
      printf './script/release_readiness_report.sh'
      ;;
  esac
}

write_failure_triage_actions() {
  local blocker_message

  printf "## Failure Triage\n"
  printf -- "- Classify each blocker with \`docs/quality/test-triage.md\` before retrying or quarantining it.\n"
  printf -- "- Quarantine requires \`docs/quality/flake-quarantine.md\` fields: owner, reason, expiry, category, and minimal reproduction command.\n"
  printf -- "- No indefinite quarantine is allowed; expired entries become blocking failures again.\n"
  if [[ "${#BLOCKER_MESSAGES[@]}" -eq 0 ]]; then
    printf -- "- [x] No blocker groups need reproduction commands in this report run.\n"
  else
    for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
      printf -- "- [ ] %s. Minimal reproduction command: \`%s\`\n" \
        "$blocker_message" \
        "$(failure_reproduction_command "$blocker_message")"
    done
  fi
  printf "\n"
}

collect_release_environment_blockers() {
  local output="$1"
  local line
  local normalized
  local lowered
  local root_prefix="$ROOT_DIR/"

  RELEASE_ENVIRONMENT_BLOCKER_MESSAGES=()

  while IFS= read -r line; do
    normalized="${line#- }"
    if [[ "$normalized" != BLOCKER:* ]]; then
      continue
    fi

    normalized="${normalized#BLOCKER: }"
    normalized="${normalized//$root_prefix/}"
    lowered="$(printf "%s" "$normalized" | tr '[:upper:]' '[:lower:]')"
    case "$lowered" in
      *password*|*token*|*secret*)
        normalized="release environment blocker contained a sensitive field; inspect verify_release_environment.sh output locally"
        ;;
    esac
    RELEASE_ENVIRONMENT_BLOCKER_MESSAGES+=("$normalized")
  done <<<"$output"
}

release_environment_route_for_blocker() {
  local blocker_message="$1"
  local lowered

  lowered="$(printf "%s" "$blocker_message" | tr '[:upper:]' '[:lower:]')"
  case "$lowered" in
    *"sensitive field"*|*"inspect verify_release_environment.sh output locally"*)
      printf "Local Inspection"
      ;;
    *"source tree"*|*"tracked source"*)
      printf "Source Hygiene"
      ;;
    *"notarization"*|*"notary"*|*"notarize"*)
      printf "Notarization"
      ;;
    *"gatekeeper"*|*"stapled"*|*"stapler"*)
      printf "Gatekeeper / Stapling"
      ;;
    *"sparkle"*|*"appcast"*|*"sufeedurl"*|*"supublicedkey"*|*"edsignature"*|*"enclosure"*)
      printf "Sparkle / Appcast"
      ;;
    *"release evidence"*|*"package evidence"*|*"manual checks"*|*"create_release_evidence"*)
      printf "Release Evidence"
      ;;
    *"signing"*|*"developer id"*|*"codesign"*|*"hardened runtime"*|*"entitlements"*)
      printf "Signing Configuration"
      ;;
    *)
      printf "Local Inspection"
      ;;
  esac
}

write_release_environment_route_group() {
  local label="$1"
  local items="$2"
  local item

  if [[ -z "$items" ]]; then
    return 0
  fi

  printf "%s blockers:\n" "$label"
  while IFS= read -r item; do
    [[ -z "$item" ]] && continue
    printf -- "- [ ] %s\n" "$item"
  done <<<"$items"
  printf "\n"
}

write_release_environment_routes() {
  local blocker_message
  local route
  local signing_items=""
  local notarization_items=""
  local sparkle_items=""
  local gatekeeper_items=""
  local evidence_items=""
  local source_hygiene_items=""
  local local_inspection_items=""

  if [[ "${#RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}" -eq 0 ]]; then
    return 0
  fi

  for blocker_message in "${RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}"; do
    route="$(release_environment_route_for_blocker "$blocker_message")"
    case "$route" in
      "Signing Configuration")
        signing_items="$(append_line "$signing_items" "$blocker_message")"
        ;;
      "Notarization")
        notarization_items="$(append_line "$notarization_items" "$blocker_message")"
        ;;
      "Sparkle / Appcast")
        sparkle_items="$(append_line "$sparkle_items" "$blocker_message")"
        ;;
      "Gatekeeper / Stapling")
        gatekeeper_items="$(append_line "$gatekeeper_items" "$blocker_message")"
        ;;
      "Release Evidence")
        evidence_items="$(append_line "$evidence_items" "$blocker_message")"
        ;;
      "Source Hygiene")
        source_hygiene_items="$(append_line "$source_hygiene_items" "$blocker_message")"
        ;;
      *)
        local_inspection_items="$(append_line "$local_inspection_items" "$blocker_message")"
        ;;
    esac
  done

  printf "## Release Environment Routes\n"
  write_release_environment_route_group "Signing Configuration" "$signing_items"
  write_release_environment_route_group "Notarization" "$notarization_items"
  write_release_environment_route_group "Sparkle / Appcast" "$sparkle_items"
  write_release_environment_route_group "Gatekeeper / Stapling" "$gatekeeper_items"
  write_release_environment_route_group "Release Evidence" "$evidence_items"
  write_release_environment_route_group "Source Hygiene" "$source_hygiene_items"
  write_release_environment_route_group "Local Inspection" "$local_inspection_items"
}

write_release_machine_local_doctor() {
  if [[ "${#RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}" -eq 0 ]]; then
    return 0
  fi

  printf "## Release Machine Local Doctor\n"
  printf -- "- Run these non-secret diagnostics on the release machine before filling release evidence:\n\n"
  printf '%s\n' '```bash'
  printf '%s\n' './script/check_release_machine_local_doctor.sh'
  printf '%s\n' 'security find-identity -p codesigning -v'
  printf '%s\n' 'ls -l packaging/signing.env packaging/notarization.env packaging/sparkle.env'
  printf '%s\n' './script/verify_signing_setup.sh'
  printf '%s\n' 'SUISUI_RELEASE_PREFLIGHT_ONLINE=1 ./script/verify_notarization_setup.sh'
  printf '%s\n' 'SUISUI_BUILD_CONFIGURATION=release SUISUI_SPARKLE_CONFIG_QUIET=1 ./script/validate_sparkle_release_config.sh'
  printf '%s\n' './script/verify_release_environment.sh'
  printf '%s\n' '```'
  printf "\n"
  printf -- "- Do not paste Developer ID certificate material, notary credentials, Sparkle private keys, tokens, or passwords into the action summary.\n"
  printf -- "- If these diagnostics report zero Developer ID identities or missing local env files, complete release-machine setup before running the generated release evidence command.\n\n"
}

collect_manual_action_blocker() {
  local action_group="$1"
  local message="$2"

  case "$action_group" in
    voiceover)
      VOICEOVER_ACTION_BLOCKERS+=("$message")
      ;;
    competitor)
      COMPETITOR_ACTION_ADVISORIES+=("$message")
      ;;
  esac
}

write_manual_evidence_blocker_actions() {
  local manual_blocker

  if [[ "${#VOICEOVER_ACTION_BLOCKERS[@]}" -gt 0 ]]; then
    printf "## Manual VoiceOver Blockers\n"
    printf -- "- Tracking issue: %s\n" "$VOICEOVER_CLOSEOUT_ISSUE_URL"
    for manual_blocker in "${VOICEOVER_ACTION_BLOCKERS[@]}"; do
      printf -- "- [ ] %s\n" "$manual_blocker"
    done
    printf "\n"
  fi

  if [[ "${#COMPETITOR_ACTION_ADVISORIES[@]}" -gt 0 ]]; then
    printf "## Competitor Hands-On Advisories\n"
    printf -- "- Tracking issue: %s\n" "$COMPETITOR_CLOSEOUT_ISSUE_URL"
    for manual_blocker in "${COMPETITOR_ACTION_ADVISORIES[@]}"; do
      printf -- "- [ ] %s\n" "$manual_blocker"
    done
    printf "\n"
  fi
}

write_release_closeout_issue_routes() {
  printf "## Release Closeout Issue Routes\n"
  printf -- "- Manual VoiceOver: %s\n" "$VOICEOVER_CLOSEOUT_ISSUE_URL"
  printf -- "- Competitor Hands-On: %s\n" "$COMPETITOR_CLOSEOUT_ISSUE_URL"
  printf -- "- Release Machine: %s\n\n" "$RELEASE_MACHINE_CLOSEOUT_ISSUE_URL"
}

write_automated_proof_gate_actions() {
  local required_gate

  printf "## Automated Proof Gates\n"
  if automated_preflight_evidence_covers "Release CI"; then
    printf -- "- [x] Automated preflight evidence accepted: \`%s\`\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
    printf -- "- Source commit: \`%s\`\n" "$(automated_preflight_context_value "Source commit")"
    printf -- "- Release candidate product source commit: \`%s\`\n" "$(automated_preflight_context_value "VoiceOver candidate source commit")"
    printf -- "- Generated at: \`%s\`\n" "$(automated_preflight_context_value "Generated at")"
    printf -- "- Runtime AX smoke: \`%s\`\n" "$(automated_preflight_context_value "Runtime AX smoke")"
    printf -- "- VoiceOver candidate: source \`%s\`, project \`%s\`, destination \`%s\`\n" \
      "$(automated_preflight_context_value "VoiceOver candidate source commit")" \
      "$(automated_preflight_context_value "VoiceOver candidate project ID")" \
      "$(automated_preflight_context_value "VoiceOver candidate selected destination")"
    printf -- "- VoiceOver candidate database: \`%s\`\n" "$(automated_preflight_context_value "VoiceOver candidate database")"
    printf -- "- This proves local automated gates only; it does not mark manual VoiceOver, competitor hands-on, signing, notarization, Sparkle, or Gatekeeper checks as passed.\n"
    for required_gate in "${AUTOMATED_PREFLIGHT_REQUIRED_GATES[@]}"; do
      printf -- "- [x] %s: passed\n" "$required_gate"
    done
  elif [[ "$AUTOMATED_PROOF_GATES" == "1" ]]; then
    printf -- "- Automated proof gates were requested in this report. Inspect the report output for pass/fail details before treating any automated gate as proven.\n"
  else
    local default_evidence_relative
    default_evidence_relative="$(automated_preflight_default_relative_path)"
    printf -- "- Run: \`SUISUI_AUTOMATED_PROOF_GATES=1 ./script/release_readiness_report.sh\`\n"
    printf -- "- Or produce clean-tree evidence: \`./script/check_automated_release_preflight.sh\` (writes \`%s\` by default).\n" "$default_evidence_relative"
    printf -- "- Optional override for non-standard evidence paths: \`SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE=%s ./script/check_automated_release_preflight.sh\`\n" "$default_evidence_relative"
    printf -- "- Then rerun: \`./script/release_readiness_report.sh\` to auto-discover \`%s\` for the current source commit.\n" "$default_evidence_relative"
    printf -- "- Explicit reuse also works: \`SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE=%s ./script/release_readiness_report.sh\`\n" "$default_evidence_relative"
  fi
  printf "\n"
}

write_voiceover_manual_evidence_invocation() {
  local mode="$1"

  printf './script/create_voiceover_evidence.sh %s \\\n' "$mode"
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --accessibility-environment "<macOS version, hardware, VoiceOver input method, clean user/install context>" \'
  printf '%s\n' '  --capture-runtime-ax-smoke \'
  printf '%s\n' '  --project-navigation-note "<VoiceOver observation for the Today, Schedule, and Projects places, the More menu lists, and selected review project navigation>" \'
  printf '%s\n' '  --project-board-detail-note "<VoiceOver observation for the seeded review project board context>" \'
  printf '%s\n' '  --open-task-note "<VoiceOver observation for focusing a seeded task card and opening details>" \'
  printf '%s\n' '  --inline-task-composer-note "<VoiceOver observation for title/detail/priority/due create flow, Command+Return, and Escape>" \'
  printf '%s\n' '  --status-controls-note "<VoiceOver observation for previous/next status controls and target status labels>" \'
  printf '%s\n' '  --task-inspector-note "<VoiceOver observation for inspector fields, summary, suggestion, save, and danger actions>" \'
  printf '%s\n' '  --inbox-voice-triage-note "<VoiceOver observation for Inbox voice detail transcript, interpretation, metadata, memo, and triage actions>" \'
  printf '%s\n' '  --today-rail-actions-note "<VoiceOver observation for Today rail next action, task detail, focus, schedule, edit, subtask, and reminder controls>" \'
  printf '%s\n' '  --save-changes-note "<VoiceOver observation proving keyboard activation saves local task changes>" \'
  printf '%s\n' '  --task-content-execution-note "<VoiceOver observation proving approved execution records reviewed task title and detail in the redacted receipt>" \'
  printf '%s\n' '  --delete-confirmation-note "<VoiceOver observation proving Delete Task opens an inline inspector confirmation panel before deletion>" \'
  printf '%s\n' '  --no-keyboard-trap-note "<VoiceOver observation proving focus leaves the toolbar, board, inspector, and inline confirmation panels>" \'
  printf '%s\n' '  --no-unlabeled-crud-note "<VoiceOver observation proving create, update, status move, local suggestion apply, automation review, approved execution, and delete controls have labels or help>" \'
  printf '%s\n' '  --confirm-manual-voiceover-pass'
}

write_voiceover_manual_evidence_command() {
  printf '%s\n' '```bash'
  write_voiceover_manual_evidence_invocation "--validate-only"
  printf '%s\n' ''
  write_voiceover_manual_evidence_invocation "--passed"
  printf '%s\n' '```'
}

write_voiceover_review_candidate_command() {
  printf '%s\n' '```bash'
  printf '%s\n' './script/prepare_voiceover_review_candidate.sh --no-launch'
  printf '%s\n' './script/prepare_voiceover_review_candidate.sh'
  printf '%s\n' '```'
}

write_competitor_hands_on_evidence_invocation() {
  local mode="$1"

  printf './script/create_competitor_hands_on_evidence.sh %s \\\n' "$mode"
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --environment "<macOS/browser versions, competitor account tiers, paid trial status>" \'
  printf '%s\n' '  --hands-on-duration "<2-4h total, including Notion/Todoist/Linear/Motion timing>" \'
  printf '%s\n' '  --notion-note "<hands-on Notion project database, board, task, and artifact observation>" \'
  printf '%s\n' '  --todoist-note "<hands-on Todoist quick add, board/list, drag movement, Today/Upcoming observation>" \'
  printf '%s\n' '  --linear-note "<hands-on Linear project/issue/status/sidebar/keyboard command observation>" \'
  printf '%s\n' '  --motion-note "<hands-on Motion dated task, prioritization, schedule/risk explanation observation>" \'
  printf '%s\n' '  --ship "<Suisui behavior to ship now based on the hands-on benchmark>" \'
  printf '%s\n' '  --defer "<behavior deferred until reliability or demand evidence is stronger>" \'
  printf '%s\n' '  --reject "<behaviors deliberately kept out of public alpha scope>" \'
  printf '%s\n' '  --benchmark-output docs/product/competitor-benchmark.md \'
  printf '%s\n' '  --confirm-manual-hands-on'
}

write_competitor_hands_on_evidence_command() {
  printf '%s\n' '```bash'
  printf '%s\n' './script/create_competitor_hands_on_evidence.sh --pending'
  printf '%s\n' '```'
  printf '%s\n' ''
  printf '%s\n' 'The pending command writes `.tmp/competitor-hands-on/hands-on-worksheet.md` and `.tmp/competitor-hands-on/create-evidence-command.sh`; the manual helper wrapper also writes `.tmp/competitor-hands-on/competitor-benchmark-pending-<commit>.md` for benchmark findings and Ship/Defer/Reject capture. Fill the worksheet during the hands-on pass, then edit that generated command, replace every placeholder with concrete observations, and run it. If you bypass the generated command file, validate first and write only after validation succeeds:'
  printf '%s\n' ''
  printf '%s\n' '```bash'
  write_competitor_hands_on_evidence_invocation "--validate-only"
  printf '%s\n' ''
  write_competitor_hands_on_evidence_invocation "--passed"
  printf '%s\n' '```'
}

phase_manual_unchecked_has_login_item_gate() {
  if [[ -z "$phase_manual_unchecked" ]]; then
    return 1
  fi

  grep -Eiq 'login item|launch at login|ログイン' <<<"$phase_manual_unchecked"
}

write_release_evidence_login_item_command() {
  printf '%s\n' '```bash'
  printf '%s\n' 'export SUISUI_RELEASE_ARTIFACT_SHA256_FILE="<path to generated DMG .sha256>"'
  printf '%s\n' '# Validate first; this must not write packaging/release-evidence.json.'
  printf '%s\n' './script/create_release_evidence.sh --validate-only \'
  printf '%s\n' '  --release-machine-launch \'
  printf '%s\n' '  --checksum-verification \'
  printf '%s\n' '  --clean-dmg-install \'
  printf '%s\n' '  --applications-folder-install \'
  printf '%s\n' '  --gatekeeper-accepted \'
  printf '%s\n' '  --clean-environment-launch \'
  printf '%s\n' '  --login-item-toggle \'
  printf '%s\n' '  --sparkle-appcast-metadata \'
  printf '%s\n' '  --manual-environment "<macOS version, hardware, clean user or VM/install context>" \'
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --note "<concrete note covering Settings launch-at-login toggle on and off in the signed app>"'
  printf '%s\n' ''
  printf '%s\n' '# Write evidence only after validation and the signed-app toggle check pass.'
  printf '%s\n' './script/create_release_evidence.sh --force \'
  printf '%s\n' '  --release-machine-launch \'
  printf '%s\n' '  --checksum-verification \'
  printf '%s\n' '  --clean-dmg-install \'
  printf '%s\n' '  --applications-folder-install \'
  printf '%s\n' '  --gatekeeper-accepted \'
  printf '%s\n' '  --clean-environment-launch \'
  printf '%s\n' '  --login-item-toggle \'
  printf '%s\n' '  --sparkle-appcast-metadata \'
  printf '%s\n' '  --manual-environment "<macOS version, hardware, clean user or VM/install context>" \'
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --note "<concrete note covering Settings launch-at-login toggle on and off in the signed app>"'
  printf '%s\n' '```'
}

write_release_machine_runbook_command() {
  printf '%s\n' '```bash'
  printf '%s\n' './script/prepare_release_machine_evidence.sh'
  printf '%s\n' ''
  printf '%s\n' '# 1. Configure local release secrets; these files stay on the release machine.'
  printf '%s\n' '[ -f packaging/signing.env ] || cp packaging/signing.env.example packaging/signing.env'
  printf '%s\n' '[ -f packaging/notarization.env ] || cp packaging/notarization.env.example packaging/notarization.env'
  printf '%s\n' '[ -f packaging/sparkle.env ] || cp packaging/sparkle.env.example packaging/sparkle.env'
  printf '%s\n' '$EDITOR packaging/signing.env packaging/notarization.env packaging/sparkle.env'
  printf '%s\n' ''
  printf '%s\n' '# 2. Validate signing and notarization prerequisites.'
  printf '%s\n' './script/verify_signing_setup.sh'
  printf '%s\n' 'SUISUI_RELEASE_PREFLIGHT_ONLINE=1 ./script/verify_notarization_setup.sh'
  printf '%s\n' ''
  printf '%s\n' '# 3. Build, sign, notarize, and package both user download and Sparkle artifacts.'
  printf '%s\n' 'SUISUI_BUILD_CONFIGURATION=release ./script/build_and_run.sh --build-only'
  printf '%s\n' './script/sign_app.sh'
  printf '%s\n' './script/notarize_app.sh'
  printf '%s\n' 'SUISUI_PACKAGE_FORMAT=all ./script/package_release.sh'
  printf '%s\n' ''
  printf '%s\n' '# 4. Generate and verify the release appcast.'
  printf '%s\n' 'SUISUI_REQUIRE_RELEASE_APPCAST=1 ./script/generate_appcast.sh'
  printf '%s\n' 'SUISUI_REQUIRE_RELEASE_APPCAST=1 ./script/verify_appcast.sh dist/releases/appcast.xml'
  printf '%s\n' ''
  printf '%s\n' '# 5. Fill the worksheet and run the generated evidence command first.'
  printf '%s\n' '$EDITOR .tmp/release-machine/release-machine-worksheet.md .tmp/release-machine/create-release-evidence-command.sh'
  printf '%s\n' '# The generated command validates first, writes evidence only after validation, then runs the final online preflight.'
  printf '%s\n' './.tmp/release-machine/create-release-evidence-command.sh'
  printf '%s\n' ''
  printf '%s\n' '# 6. Fallback only: manually bind release evidence to the generated DMG checksum if you cannot use the generated command.'
  printf '%s\n' 'source packaging/app_metadata.env'
  printf '%s\n' 'export SUISUI_RELEASE_ARTIFACT_SHA256_FILE="dist/releases/$APP_NAME-$MARKETING_VERSION+$CURRENT_PROJECT_VERSION.dmg.sha256"'
  printf '%s\n' '# Validate first; this must not write packaging/release-evidence.json.'
  printf '%s\n' './script/create_release_evidence.sh --validate-only \'
  printf '%s\n' '  --release-machine-launch \'
  printf '%s\n' '  --checksum-verification \'
  printf '%s\n' '  --clean-dmg-install \'
  printf '%s\n' '  --applications-folder-install \'
  printf '%s\n' '  --gatekeeper-accepted \'
  printf '%s\n' '  --clean-environment-launch \'
  printf '%s\n' '  --login-item-toggle \'
  printf '%s\n' '  --sparkle-appcast-metadata \'
  printf '%s\n' '  --manual-environment "<macOS version, hardware, clean user or VM/install context>" \'
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --note "<concrete note covering every enabled manual release flag>"'
  printf '%s\n' ''
  printf '%s\n' '# Write evidence only after validation and every manual check pass.'
  printf '%s\n' './script/create_release_evidence.sh --force \'
  printf '%s\n' '  --release-machine-launch \'
  printf '%s\n' '  --checksum-verification \'
  printf '%s\n' '  --clean-dmg-install \'
  printf '%s\n' '  --applications-folder-install \'
  printf '%s\n' '  --gatekeeper-accepted \'
  printf '%s\n' '  --clean-environment-launch \'
  printf '%s\n' '  --login-item-toggle \'
  printf '%s\n' '  --sparkle-appcast-metadata \'
  printf '%s\n' '  --manual-environment "<macOS version, hardware, clean user or VM/install context>" \'
  printf '%s\n' '  --checked-by "<reviewer name>" \'
  printf '%s\n' '  --note "<concrete note covering every enabled manual release flag>"'
  printf '%s\n' ''
  printf '%s\n' '# 7. Final release-machine validation.'
  printf '%s\n' 'SUISUI_RELEASE_PREFLIGHT_ONLINE=1 ./script/verify_release_environment.sh'
  printf '%s\n' '```'
}

manual_command_helper_is_pinned_to_current_source_commit() {
  local helper_path="$1"
  local expected_commit="$2"

  [[ -f "$helper_path" ]] || return 1

  grep -Eq "^[[:space:]]*EXPECTED_SOURCE_COMMIT=(\"$expected_commit\"|'$expected_commit'|$expected_commit)[[:space:]]*$" "$helper_path"
}

manual_markdown_helper_contains_current_source_commit() {
  local helper_path="$1"
  local expected_commit="$2"

  [[ -f "$helper_path" ]] || return 1

  grep -Fxq -- "- Source commit: \`$expected_commit\`" "$helper_path" ||
    grep -Fxq -- "- Release candidate source commit: \`$expected_commit\`" "$helper_path"
}

voiceover_launch_env_contains_current_source_commit() {
  local helper_path="$1"
  local expected_commit="$2"

  [[ -f "$helper_path" ]] || return 1

  grep -Eq "^SUISUI_VOICEOVER_REVIEW_SOURCE_COMMIT=(\"$expected_commit\"|'$expected_commit'|$expected_commit)[[:space:]]*$" "$helper_path" &&
    grep -Eq "^SUISUI_VOICEOVER_REVIEW_PROJECT_ID=(\"[1-9][0-9]*\"|'[1-9][0-9]*'|[1-9][0-9]*)[[:space:]]*$" "$helper_path"
}

manual_helper_contains_current_source_commit() {
  local helper_path="$1"
  local expected_commit="$2"

  case "$helper_path" in
    *.sh)
      manual_command_helper_is_pinned_to_current_source_commit "$helper_path" "$expected_commit"
      ;;
    .tmp/voiceover-review/launch.env|*/.tmp/voiceover-review/launch.env)
      voiceover_launch_env_contains_current_source_commit "$helper_path" "$expected_commit"
      ;;
    *)
      manual_markdown_helper_contains_current_source_commit "$helper_path" "$expected_commit"
      ;;
  esac
}

write_manual_helper_freshness_item() {
  local label="$1"
  local success_phrase="$2"
  local relative_path="$3"
  local expected_commit="$4"
  local commit_context="$5"
  local helper_path="$ROOT_DIR/$relative_path"

  if [[ ! -f "$helper_path" ]]; then
    printf -- "- [ ] %s missing for %s: \`%s\`\n" "$label" "$commit_context" "$relative_path"
    return 1
  elif manual_helper_contains_current_source_commit "$helper_path" "$expected_commit"; then
    printf -- "- [x] %s %s %s: \`%s\`\n" "$label" "$success_phrase" "$commit_context" "$relative_path"
    return 0
  else
    printf -- "- [ ] %s is stale or not pinned to %s \`%s\`: \`%s\`\n" "$label" "$commit_context" "$expected_commit" "$relative_path"
    return 1
  fi
}

collect_stale_manual_helper_previews() {
  local expected_commit="$1"
  local file
  local basename

  for file in "$ROOT_DIR"/.tmp/voiceover-review/accessibility-voiceover-pending-*.md; do
    [[ -e "$file" ]] || continue
    basename="${file##*/}"
    [[ "$basename" == "accessibility-voiceover-pending-$expected_commit.md" ]] && continue
    printf '%s\n' "${file#"$ROOT_DIR/"}"
  done

  for file in "$ROOT_DIR"/.tmp/competitor-hands-on/competitor-hands-on-pending-*.md; do
    [[ -e "$file" ]] || continue
    basename="${file##*/}"
    [[ "$basename" == "competitor-hands-on-pending-$expected_commit.md" ]] && continue
    printf '%s\n' "${file#"$ROOT_DIR/"}"
  done

  for file in "$ROOT_DIR"/.tmp/competitor-hands-on/competitor-benchmark-pending-*.md; do
    [[ -e "$file" ]] || continue
    basename="${file##*/}"
    [[ "$basename" == "competitor-benchmark-pending-$expected_commit.md" ]] && continue
    printf '%s\n' "${file#"$ROOT_DIR/"}"
  done

  file="$ROOT_DIR/.tmp/competitor-hands-on/evidence.md"
  if [[ -e "$file" ]]; then
    printf '%s\n' "${file#"$ROOT_DIR/"}"
  fi
}

write_ignored_stale_manual_helper_preview_actions() {
  local expected_commit="$1"
  local stale_previews
  stale_previews="$(collect_stale_manual_helper_previews "$expected_commit")"

  if [[ -z "$stale_previews" ]]; then
    return 0
  fi

  printf "## Ignored Stale Manual Helper Previews\n"
  while IFS= read -r stale_preview; do
    [[ -n "$stale_preview" ]] || continue
    printf -- "- [!] \`%s\` is ignored because the release-candidate source commit is \`%s\`.\n" "$stale_preview" "$expected_commit"
  done <<<"$stale_previews"
  printf -- "- These stale previews do not unblock readiness; use the release-candidate helper paths above or rerun \`./script/prepare_release_manual_helpers.sh\`.\n"
  printf -- "- Optional cleanup: run \`./script/prepare_release_manual_helpers.sh --prune-stale\` after committing source changes to remove ignored old pending previews and legacy default previews without writing passed evidence.\n\n"
}

write_manual_helper_freshness_actions() {
  local manual_expected_commit release_expected_commit
  local manual_commit_context="release-candidate source commit"
  local release_commit_context="release evidence source commit"
  local stale_or_missing=0
  manual_expected_commit="$(manual_release_evidence_source_commit)"
  release_expected_commit="$(source_commit)"

  printf "## Manual Review Helper Freshness\n"
  write_manual_helper_freshness_item \
    "VoiceOver pending preview" \
    "is generated for" \
    ".tmp/voiceover-review/accessibility-voiceover-pending-$manual_expected_commit.md" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "VoiceOver launch env" \
    "is pinned to" \
    ".tmp/voiceover-review/launch.env" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "VoiceOver worksheet" \
    "is generated for" \
    ".tmp/voiceover-review/voiceover-worksheet.md" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "VoiceOver evidence command" \
    "is pinned to" \
    ".tmp/voiceover-review/create-evidence-command.sh" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Competitor pending evidence" \
    "is generated for" \
    ".tmp/competitor-hands-on/competitor-hands-on-pending-$manual_expected_commit.md" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Competitor benchmark pending worksheet" \
    "is generated for" \
    ".tmp/competitor-hands-on/competitor-benchmark-pending-$manual_expected_commit.md" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Competitor worksheet" \
    "is generated for" \
    ".tmp/competitor-hands-on/hands-on-worksheet.md" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Competitor evidence command" \
    "is pinned to" \
    ".tmp/competitor-hands-on/create-evidence-command.sh" \
    "$manual_expected_commit" \
    "$manual_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Release machine worksheet" \
    "is generated for" \
    ".tmp/release-machine/release-machine-worksheet.md" \
    "$release_expected_commit" \
    "$release_commit_context" || stale_or_missing=1
  write_manual_helper_freshness_item \
    "Release evidence command" \
    "is pinned to" \
    ".tmp/release-machine/create-release-evidence-command.sh" \
    "$release_expected_commit" \
    "$release_commit_context" || stale_or_missing=1

  if [[ "$stale_or_missing" -ne 0 ]]; then
    printf "\n"
    printf "NEXT: regenerate manual review helpers for the current release candidate before running any passed-evidence command.\n"
    printf '%s\n' '```bash'
    printf '%s\n' './script/prepare_release_manual_helpers.sh'
    printf '%s\n' '```'
  fi
  printf "\n"

  write_ignored_stale_manual_helper_preview_actions "$manual_expected_commit"
}

write_release_actions() {
  local status="$1"
  local action_path="$RELEASE_ACTIONS_FILE"
  local effective_blocker_count="$BLOCKER_COUNT"
  local advisory_message

  if [[ "$STRICT_PRODUCT_RESEARCH" -eq 1 ]]; then
    effective_blocker_count=$((effective_blocker_count + ADVISORY_COUNT))
  fi

  if [[ -z "$action_path" ]]; then
    return 0
  fi

  if [[ "$action_path" != /* ]]; then
    action_path="$ROOT_DIR/$action_path"
  fi

  mkdir -p "$(dirname "$action_path")"
  {
    printf "# Suisui Release Actions\n\n"
    case "$status" in
      blocked)
        printf "Status: blocked\n"
        ;;
      ready_with_advisories)
        printf "Status: ready_with_advisories\n"
        ;;
      ready)
        printf "Status: ready\n"
        ;;
      *)
        printf "Status: %s\n" "$status"
        ;;
    esac
    printf "Generated at: %s\n" "$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')"
    printf "Report schema version: %d\n" "$RELEASE_READINESS_SCHEMA_VERSION"
    printf "Source commit: %s\n" "$(source_commit)"
    printf "Release-candidate product source commit: %s\n" "$(manual_release_evidence_source_commit)"
    printf "Artifact identity: %s\n" "$(release_artifact_identity)"
    printf "Tracked source tree: %s\n" "$(tracked_source_tree_status)"
    printf "Blocker groups: %d\n\n" "$effective_blocker_count"
    printf "Advisory groups: %d\n\n" "$ADVISORY_COUNT"
    printf "This file is an action summary, not release evidence.\n"
    printf "It does not mark manual VoiceOver, competitor hands-on, signing, notarization, Sparkle, or Gatekeeper checks as passed.\n\n"

    printf "## Manual-only evidence boundary\n"
    # Manual evidence is a release trust boundary: generated summaries can route work, but must not create proof for observations that did not happen.
    printf -- "- Do not ask an LLM, automation, or this action summary to create passed evidence for manual VoiceOver, competitor hands-on, signing, notarization, Sparkle, Gatekeeper, clean install, or Launch at Login checks without the real pass.\n"
    printf -- "- Use generated commands only after the corresponding worksheet is filled with concrete observations from the real release-candidate app or release artifact.\n\n"

    printf "## Persistent Manual Unblocker Runbook\n"
    printf -- "- Use \`docs/release/manual-unblockers.md\` as the tracked checklist for Manual VoiceOver, Competitor Hands-On, and Release Machine lanes.\n"
    printf -- "- Use the persistent runbook above as the stable checklist when this generated action summary is replaced or regenerated.\n\n"

    write_release_closeout_issue_routes

    printf "## Product-Out Gap Ledger\n"
    printf -- "- Google Calendar live sync is deferred to post-alpha issue #434 and is not a Public Alpha blocker.\n"
    printf -- "- Use \`docs/release/product-out-gap-ledger.md\` to keep local OSS TTS packaged runtime, Daily Planning VoiceOver closeout, competitor hands-on, release-machine signing/notarization/Sparkle, and UI evidence refresh classified as Blocker, Accepted Risk, or Deferred.\n"
    printf -- "- Update the ledger when a blocker becomes an accepted risk or a Phase16/17 deferred item.\n"
    printf -- "- The ledger is planning state only; release evidence still comes from the verifier and evidence files referenced below.\n\n"

    printf "## Manual Finding Regression Bridge\n"
    printf -- "- Use \`docs/quality/manual-to-automated-regression.md\` to route any manual VoiceOver, competitor, or release-machine finding back into source/runtime/visual regression coverage.\n"
    printf -- "- VoiceOver findings should link to AX/source tests before the manual evidence is treated as closed.\n"
    printf -- "- Competitor hands-on deltas should link to \`docs/product/competitor-benchmark.md\`, a Phase task, or a focused UI regression test.\n"
    printf -- "- Release-machine failures should link to \`script/verify_release_environment.sh\` or \`Tests/SuisuiCoreTests/ReleasePipelineTests.swift\`.\n\n"

    printf "## Quality Status Dashboard\n"
    printf -- "- Run \`script/quality_status_report.sh\` before rerunning readiness to classify lightweight PR gate, focused tests, runtime smoke, visual smoke, and manual evidence gaps.\n"
    printf -- "- It is a quality triage aid, not release evidence; release readiness still depends on evidence-specific gates below.\n\n"

    write_operator_priority_queue

    printf "## Current Blocker Groups\n"
    if [[ "$effective_blocker_count" -eq 0 ]]; then
      printf -- "- [x] No blocker groups were recorded in this report run.\n"
    else
      if [[ "${#BLOCKER_MESSAGES[@]}" -gt 0 ]]; then
        for blocker_message in "${BLOCKER_MESSAGES[@]}"; do
          printf -- "- [ ] %s\n" "$blocker_message"
        done
      fi
      if [[ "$STRICT_PRODUCT_RESEARCH" -eq 1 && "${#ADVISORY_MESSAGES[@]}" -gt 0 ]]; then
        for advisory_message in "${ADVISORY_MESSAGES[@]}"; do
          printf -- "- [ ] strict product research: %s\n" "$advisory_message"
        done
      fi
    fi
    printf "\n"

    printf "## Current Advisories\n"
    if [[ "${#ADVISORY_MESSAGES[@]}" -eq 0 ]]; then
      printf -- "- [x] No advisories were recorded in this report run.\n"
    else
      for advisory_message in "${ADVISORY_MESSAGES[@]}"; do
        printf -- "- [ ] %s\n" "$advisory_message"
      done
    fi
    printf "\n"

    write_failure_triage_actions

    write_blocker_bucket_summary

    write_local_product_gate_status

    if [[ -n "$phase_implementation_unchecked" || -n "$phase_manual_unchecked" ]]; then
      printf "## Phase Checklist Items\n"
      if [[ -n "$phase_implementation_unchecked" ]]; then
        printf "Unchecked implementation phase items:\n"
        while IFS= read -r phase_item; do
          printf -- "- [ ] %s\n" "${phase_item#"$ROOT_DIR/"}"
        done <<<"$phase_implementation_unchecked"
        printf "\n"
      fi
      if [[ -n "$phase_manual_unchecked" ]]; then
        printf "Unchecked manual/release phase gates:\n"
        while IFS= read -r phase_item; do
          printf -- "- [ ] %s\n" "${phase_item#"$ROOT_DIR/"}"
        done <<<"$phase_manual_unchecked"
        printf "\n"
      fi
    fi

    write_phase_manual_gate_routes

    if [[ "${#RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}" -gt 0 ]]; then
      printf "## Release Environment Blockers\n"
      for release_environment_blocker in "${RELEASE_ENVIRONMENT_BLOCKER_MESSAGES[@]}"; do
        printf -- "- [ ] %s\n" "$release_environment_blocker"
      done
      printf "\n"
      write_release_machine_local_doctor
      write_release_environment_routes
    fi

    write_manual_evidence_blocker_actions

    write_automated_proof_gate_actions

    printf "## Manual Evidence Source Hygiene\n"
    printf -- "- Direct manual evidence scripts enforce the same clean tracked source tree guard before writing passed evidence.\n"
    printf -- "- This includes \`./script/create_voiceover_evidence.sh --passed\`, \`./script/create_competitor_hands_on_evidence.sh --passed\`, and \`./script/create_release_evidence.sh\`.\n"
    printf -- "- Release-machine evidence must include \`generator.name: script/create_release_evidence.sh\`; hand-written \`packaging/release-evidence.json\` files without that canonical generator field stay blocked by \`verify_release_environment.sh\`.\n"
    printf -- "- Generated manual/release command files must fail validation until every placeholder is replaced.\n"
    printf -- "- A passing \`--validate-only\` run only means the command is ready to write evidence; it does not mean the manual pass is complete.\n"
    printf -- "- Do not bypass the generated command files to work around a dirty tree. Commit or revert tracked source changes, regenerate the candidate/worksheet command, then record evidence for the current release candidate.\n\n"

    write_manual_helper_freshness_actions

    printf "## Manual VoiceOver\n"
    printf -- "- Prepare the deterministic review candidate before the manual pass. Use \`--no-launch\` to inspect the isolated database first, then run without it to build and open the candidate app.\n\n"
    write_voiceover_review_candidate_command
    printf "\n"
    printf -- "- The candidate writes \`.tmp/voiceover-review/accessibility-voiceover-pending-<commit>.md\` so you can inspect the release-candidate context without modifying tracked evidence.\n"
    printf -- "- For this action summary, the expected pending preview path is \`.tmp/voiceover-review/accessibility-voiceover-pending-%s.md\`.\n" "$(manual_release_evidence_source_commit)"
    printf -- "- The candidate writes \`.tmp/voiceover-review/launch.env\` with \`SUISUI_VOICEOVER_REVIEW_SOURCE_COMMIT\` and \`SUISUI_VOICEOVER_REVIEW_PROJECT_ID\`; verify those values before launching the manual VoiceOver pass.\n"
    printf -- "- The candidate writes \`.tmp/voiceover-review/voiceover-worksheet.md\`; fill it during the real VoiceOver pass and mark it \`Status: completed\` before running the generated command.\n"
    printf -- "- The candidate writes \`.tmp/voiceover-review/create-evidence-command.sh\` with the same database/project context and reads reviewer, environment, and focus observations from the completed worksheet.\n"
    printf -- "- The generated VoiceOver evidence command is pinned to a clean tracked source tree and the release-candidate source commit it was created for. Rerun \`./script/prepare_release_manual_helpers.sh\` after source changes instead of reusing an older command.\n"
    printf -- "- The generated VoiceOver evidence command also refuses to run until \`.tmp/voiceover-review/voiceover-worksheet.md\` is \`Status: completed\`, pinned to the same source commit and candidate database, free of pending/unchecked/template markers, and filled.\n"
    printf -- "- Inbox voice triage and Today rail actions notes are required for #5/#6 P0 cockpit closeout; do not reuse older Project Board-only VoiceOver evidence.\n"
    printf -- "- Task content execution note must mention the redacted receipt, reviewed title, and reviewed detail; a reachable Run approved plan control alone is not release evidence.\n"
    printf -- "- Run the generated \`--validate-only\` command first; it performs the same passed-evidence validation without writing \`docs/release/evidence/accessibility-voiceover.md\`.\n"
    printf -- "- Run the source/runtime accessibility preflight first, then perform a real VoiceOver pass.\n"
    printf -- "- If you do not use the generated command file, replace every placeholder below with concrete observations from the real release-candidate app before running it.\n\n"
    write_voiceover_manual_evidence_command
    printf "\n"
    printf -- "- Required evidence stays manual: concrete Project navigation -> Project board detail -> Open task -> Inline Task Composer -> Status controls -> Task inspector observations.\n\n"

    printf "## Competitor Hands-On\n"
    printf -- "- Complete the 2-4 hour Notion, Todoist, Linear, and Motion hands-on pass to close the Product Research advisory; it is not a Public Alpha distribution gate.\n"
    printf -- "- Run \`./script/prepare_release_manual_helpers.sh\` first if you want release-candidate pending helper files for review.\n"
    printf -- "- The competitor helper files include \`.tmp/competitor-hands-on/hands-on-worksheet.md\`, \`.tmp/competitor-hands-on/competitor-benchmark-pending-%s.md\`, and \`.tmp/competitor-hands-on/create-evidence-command.sh\`.\n" "$(manual_release_evidence_source_commit)"
    printf -- "- For this action summary, the expected pending evidence path is \`.tmp/competitor-hands-on/competitor-hands-on-pending-%s.md\`.\n" "$(manual_release_evidence_source_commit)"
    printf -- "- The generated competitor hands-on evidence command is pinned to a clean tracked source tree and the release-candidate source commit it was created for. Rerun \`./script/prepare_release_manual_helpers.sh\` after source changes instead of reusing an older command.\n"
    printf -- "- The generated competitor hands-on evidence command also refuses to run until \`.tmp/competitor-hands-on/hands-on-worksheet.md\` and \`.tmp/competitor-hands-on/competitor-benchmark-pending-%s.md\` are \`Status: completed\`, pinned to the same source commit, free of pending/unchecked/template markers, and filled.\n" "$(manual_release_evidence_source_commit)"
    printf -- "- Run the generated \`--validate-only\` command first; it performs the same passed-evidence validation without writing \`docs/release/evidence/competitor-hands-on.md\` or \`docs/product/competitor-benchmark.md\`.\n"
    printf -- "- The passed command requires \`--hands-on-duration\` with a real 2-4 hour total and per-competitor timing for Notion, Todoist, Linear, and Motion.\n"
    printf -- "- Replace every placeholder below with concrete observations and Ship / Defer / Reject decisions before running it.\n\n"
    write_competitor_hands_on_evidence_command
    printf "\n"
    printf -- "- Record Ship / Defer / Reject decisions and keep external SaaS sync/team workflow outside public alpha scope.\n\n"

    if phase_manual_unchecked_has_login_item_gate; then
      printf "## Login Item Manual Check\n"
      printf -- "- Login item evidence is recorded through \`script/create_release_evidence.sh\`, not a standalone checkbox.\n"
      printf -- "- Use the signed and notarized app installed from the release artifact, toggle Launch at Login on and off in Settings, and record the concrete environment/note.\n"
      printf -- "- This command also binds the login item evidence to the packaged artifact, Developer ID signing context, notary profile, Sparkle metadata, and release evidence source commit.\n\n"
      write_release_evidence_login_item_command
      printf "\n"
      printf -- "- Do not mark Phase4 login item complete until \`verify_release_environment.sh\` accepts \`manualChecks.loginItemToggle=true\` from this evidence.\n\n"
    fi

    printf "## Release Machine\n"
    printf -- "- Follow \`docs/release/checklist.md\` on the release machine.\n"
    printf -- "- Run \`./script/prepare_release_machine_evidence.sh\` first to create \`.tmp/release-machine/release-machine-worksheet.md\` and \`.tmp/release-machine/create-release-evidence-command.sh\` before performing manual release checks.\n"
    printf -- "- The generated release-machine evidence command is pinned to a clean tracked source tree and the release evidence source commit it was created for. Rerun \`./script/prepare_release_manual_helpers.sh\` after source changes instead of reusing an older command.\n"
    printf -- "- The generated release-machine evidence command also refuses to run until \`.tmp/release-machine/release-machine-worksheet.md\` is \`Status: completed\`, pinned to the same source commit, free of pending/unchecked/template markers, and filled.\n"
    printf -- "- Run the generated \`--validate-only\` release evidence command first; it performs the same validation without writing \`packaging/release-evidence.json\`.\n"
    printf -- "- Configure \`packaging/signing.env\`, \`packaging/notarization.env\`, production Sparkle feed/key, signed/notarized/stapled app, appcast metadata, and \`packaging/release-evidence.json\`.\n"
    printf -- "- Verify with \`./script/verify_release_environment.sh\` before expecting the readiness report to pass.\n"
    printf -- "- Replace placeholders below with production values and real manual observations before running the commands.\n\n"
    write_release_machine_runbook_command
    printf "\n"
  } >"$action_path"

  printf "Release action summary written to %s\n" "${action_path#"$ROOT_DIR/"}"
}

append_line() {
  local current="$1"
  local line="$2"

  if [[ -n "$current" ]]; then
    current+=$'\n'
  fi
  current+="$line"
  printf "%s" "$current"
}

phase_manual_gate_route_for_item() {
  local item="$1"
  local lowered

  lowered="$(printf "%s" "$item" | tr '[:upper:]' '[:lower:]')"
  case "$lowered" in
    *voiceover*|*accessibility*|*focus\ order*|*button\ help*|*destructive\ confirmation*|*支援技術*)
      printf "Manual VoiceOver"
      ;;
    *notion*|*todoist*|*linear*|*motion*|*competitor*|*benchmark*|*競合*)
      printf "Competitor Hands-On"
      ;;
    *developer\ id*|*signing*|*signed*|*codesign*|*notarization*|*notarized*|*gatekeeper*|*sparkle*|*appcast*|*clean\ environment*|*download*|*署名*|*公証*)
      printf "Release Machine"
      ;;
    *login\ item*|*launch\ at\ login*|*ログイン*)
      printf "Login Item Manual Check"
      ;;
    *)
      printf "Manual Review"
      ;;
  esac
}

phase_manual_unchecked_manual_review_items() {
  local item
  local route
  local manual_review_items=""

  if [[ -z "$phase_manual_unchecked" ]]; then
    return 0
  fi

  while IFS= read -r item; do
    [[ -z "$item" ]] && continue
    route="$(phase_manual_gate_route_for_item "$item")"
    if [[ "$route" == "Manual Review" ]]; then
      manual_review_items="$(append_line "$manual_review_items" "$item")"
    fi
  done <<<"$phase_manual_unchecked"

  printf "%s" "$manual_review_items"
}

write_phase_manual_route_group() {
  local label="$1"
  local items="$2"
  local item

  if [[ -z "$items" ]]; then
    return 0
  fi

  printf "%s phase gates:\n" "$label"
  while IFS= read -r item; do
    [[ -z "$item" ]] && continue
    printf -- "- [ ] %s\n" "${item#"$ROOT_DIR/"}"
  done <<<"$items"
  printf "\n"
}

write_phase_manual_gate_routes() {
  local item
  local route
  local voiceover_items=""
  local competitor_items=""
  local release_machine_items=""
  local login_item_items=""
  local manual_review_items=""

  if [[ -z "$phase_manual_unchecked" ]]; then
    return 0
  fi

  while IFS= read -r item; do
    [[ -z "$item" ]] && continue
    route="$(phase_manual_gate_route_for_item "$item")"
    case "$route" in
      "Manual VoiceOver")
        voiceover_items="$(append_line "$voiceover_items" "$item")"
        ;;
      "Competitor Hands-On")
        competitor_items="$(append_line "$competitor_items" "$item")"
        ;;
      "Release Machine")
        release_machine_items="$(append_line "$release_machine_items" "$item")"
        ;;
      "Login Item Manual Check")
        login_item_items="$(append_line "$login_item_items" "$item")"
        ;;
      *)
        manual_review_items="$(append_line "$manual_review_items" "$item")"
        ;;
    esac
  done <<<"$phase_manual_unchecked"

  printf "## Phase Manual Gate Routes\n"
  write_phase_manual_route_group "Manual VoiceOver" "$voiceover_items"
  write_phase_manual_route_group "Competitor Hands-On" "$competitor_items"
  write_phase_manual_route_group "Release Machine" "$release_machine_items"
  write_phase_manual_route_group "Login Item Manual Check" "$login_item_items"
  write_phase_manual_route_group "Manual Review" "$manual_review_items"
}

is_placeholder_checked_by() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[[:punct:]]+/ /g; s/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g')"
  case "$normalized" in
    name|\
    reviewer|\
    "reviewer name"|\
    "release reviewer"|\
    "product reviewer"|\
    tester|\
    qa|\
    unknown|\
    tbd|\
    todo|\
    n/a|\
    na)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_placeholder_macos_version() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[[:punct:]]+/ /g; s/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g')"
  case "$normalized" in
    macos|\
    "macos version"|\
    "macos unknown"|\
    unknown|\
    tbd|\
    todo|\
    placeholder|\
    sample|\
    example|\
    "replace me")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_boilerplate_voiceover_note() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[[:punct:]]+/ /g; s/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g')"
  case "$normalized" in
    verified|\
    checked|\
    confirmed|\
    passed|\
    ok|\
    okay|\
    works|\
    "looks good"|\
    "all good"|\
    "no issue"|\
    "no issues"|\
    "concrete voiceover observation"*|\
    "voiceover observation"*|\
    "manual pass complete"|\
    "manual pass completed")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

voiceover_task_content_execution_note_covers_receipt() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  grep -Eiq 'receipt' <<<"$normalized" &&
    grep -Eiq 'title' <<<"$normalized" &&
    grep -Eiq 'detail|body' <<<"$normalized"
}

voiceover_inbox_voice_triage_note_covers_p0() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

  grep -Eiq 'inbox' <<<"$normalized" &&
    grep -Eiq 'transcript' <<<"$normalized" &&
    grep -Eiq 'interpretation' <<<"$normalized" &&
    grep -Eiq 'metadata' <<<"$normalized" &&
    grep -Eiq 'memo' <<<"$normalized" &&
    grep -Eiq 'make[[:space:]-]*task' <<<"$normalized" &&
    grep -Eiq 'schedule' <<<"$normalized" &&
    grep -Eiq 'review[[:space:]-]*later' <<<"$normalized" &&
    grep -Eiq 'project' <<<"$normalized" &&
    grep -Eiq 'triage' <<<"$normalized"
}

voiceover_today_rail_actions_note_covers_p0() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

  grep -Eiq 'today' <<<"$normalized" &&
    grep -Eiq 'rail' <<<"$normalized" &&
    grep -Eiq 'next[[:space:]-]*action' <<<"$normalized" &&
    grep -Eiq 'task[[:space:]-]*detail' <<<"$normalized" &&
    grep -Eiq 'focus' <<<"$normalized" &&
    grep -Eiq 'schedule' <<<"$normalized" &&
    grep -Eiq 'edit' <<<"$normalized" &&
    grep -Eiq 'subtask' <<<"$normalized" &&
    grep -Eiq 'reminder' <<<"$normalized"
}

is_boilerplate_competitor_value() {
  local normalized
  normalized="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[[:punct:]]+/ /g; s/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g')"
  case "$normalized" in
    verified|\
    checked|\
    confirmed|\
    passed|\
    ok|\
    okay|\
    works|\
    "looks good"|\
    "all good"|\
    "no issue"|\
    "no issues"|\
    "hands on complete"|\
    "hands on completed"|\
    "manual pass complete"|\
    "manual pass completed"|\
    "concrete notion observation"*|\
    "concrete todoist observation"*|\
    "concrete linear observation"*|\
    "concrete motion observation"*|\
    "hands on notion project database board task and artifact observation"|\
    "hands on todoist quick add board list drag movement today upcoming observation"|\
    "hands on linear project issue detail keyboard command and triage observation"|\
    "hands on linear project issue status sidebar keyboard command observation"|\
    "hands on motion scheduling risk deadline change and recommendation explanation observation"|\
    "hands on motion dated task prioritization schedule risk explanation observation"|\
    "suisui public alpha behavior to ship based on the benchmark"|\
    "suisui behavior to ship now based on the hands on benchmark"|\
    "public alpha behavior observed during the hands on pass that should ship"|\
    "behavior to defer until stronger reliability or demand evidence exists"|\
    "behavior deferred until reliability or demand evidence is stronger"|\
    "behavior observed but deferred until stronger reliability or demand evidence exists"|\
    "behavior to keep out of public alpha scope"|\
    "behaviors deliberately kept out of public alpha scope")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

competitor_hands_on_total_minutes() {
  local value="$1"
  local normalized
  local total_segment
  normalized="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')"
  total_segment="${normalized%%total*}"
  if [[ "$total_segment" == "$normalized" ]]; then
    total_segment="$normalized"
  fi

  awk '
    {
      total = 0
      for (i = 1; i <= NF; i++) {
        token = $i
        gsub(/[^0-9.a-z]/, "", token)
        if (token ~ /^[0-9]+(\.[0-9]+)?h(r|rs|our|ours)?$/) {
          number = token
          sub(/h.*/, "", number)
          total += number * 60
        } else if (token ~ /^[0-9]+(\.[0-9]+)?m(in|ins|inute|inutes)?$/) {
          number = token
          sub(/m.*/, "", number)
          total += number
        }
      }
      printf "%d\n", total + 0.5
    }
  ' <<<"$total_segment"
}

competitor_hands_on_duration_is_valid() {
  local value="$1"
  local normalized
  local total_minutes
  local competitor

  normalized="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')"
  if grep -Eiq '<|>|2-4h|including notion|(^|[^[:alnum:]_])(todo|tbd|placeholder|sample|example)([^[:alnum:]_]|$)|replace me' <<<"$normalized"; then
    return 1
  fi

  total_minutes="$(competitor_hands_on_total_minutes "$value")"
  if [[ "$total_minutes" -lt 120 || "$total_minutes" -gt 240 ]]; then
    return 1
  fi

  for competitor in notion todoist linear motion; do
    if ! grep -Eiq "$competitor[^0-9]*[0-9]+([.][0-9]+)?[[:space:]]*(h|hr|hrs|hour|hours|m|min|mins|minute|minutes)" <<<"$normalized"; then
      return 1
    fi
  done
}

is_manual_phase_gate() {
  local item="$1"
  grep -Eiq '(手動確認|実機|支援技術|VoiceOver|hands-on|2-4[[:space:]]*hour|2-4時間|Developer ID|notarization|notarized|公証|Gatekeeper|clean environment|clean 環境|別ユーザー|login item|signed app|signed / notarized|署名|release-machine|manual evidence)' <<<"$item"
}

is_iso_date() {
  local value="$1"
  local normalized
  value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 1
  normalized="$(/bin/date -j -f '%Y-%m-%d' "$value" '+%Y-%m-%d' 2>/dev/null)" || return 1
  [[ "$normalized" == "$value" ]]
}

is_future_date() {
  local value="$1"
  local today
  value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  today="$(/bin/date '+%Y-%m-%d')"
  is_iso_date "$value" && [[ "$value" > "$today" ]]
}

is_utc_timestamp() {
  local value="$1"
  local normalized
  value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || return 1
  normalized="$(/bin/date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$value" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)" || return 1
  [[ "$normalized" == "$value" ]]
}

is_future_utc_timestamp() {
  local value="$1"
  local timestamp_seconds now_seconds
  value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  is_utc_timestamp "$value" || return 1
  timestamp_seconds="$(/bin/date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$value" '+%s' 2>/dev/null)" || return 1
  now_seconds="$(/bin/date -u '+%s')"
  [[ "$timestamp_seconds" -gt "$now_seconds" ]]
}

assert_screenshot_has_visible_content() {
  local image_path="$1"
  /usr/bin/swift "$ROOT_DIR/script/ui_evidence_content_check.swift" "$image_path"
}

visual_manifest_artifact_rows() {
  local manifest_path="$1"
  local expected_count="$2"

  python3 - "$manifest_path" "$expected_count" <<'PY'
import json
import re
import sys

manifest_path, expected_count_text = sys.argv[1:3]
expected_count = int(expected_count_text)
try:
    with open(manifest_path, encoding="utf-8") as manifest_file:
        manifest = json.load(manifest_file)
except (OSError, UnicodeError, json.JSONDecodeError):
    raise SystemExit("visual manifest could not be parsed")
if not isinstance(manifest, dict):
    raise SystemExit("visual manifest root must be an object")

screens = manifest.get("screens")
if not isinstance(screens, list):
    raise SystemExit("visual manifest screens must be an array")

artifact_rows = []
seen_artifacts = set()
safe_artifact = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*\.png$")
for screen in screens:
    if not isinstance(screen, dict):
        raise SystemExit("visual manifest screen entry must be an object")
    viewport = screen.get("viewport")
    artifacts = screen.get("artifacts")
    themes = screen.get("themes")
    if not isinstance(viewport, dict) or not isinstance(artifacts, dict):
        raise SystemExit("visual manifest screen is missing viewport or artifacts")
    width = viewport.get("width")
    height = viewport.get("height")
    if not isinstance(width, int) or isinstance(width, bool) or width <= 0:
        raise SystemExit("visual manifest viewport width must be a positive integer")
    if not isinstance(height, int) or isinstance(height, bool) or height <= 0:
        raise SystemExit("visual manifest viewport height must be a positive integer")
    if (
        not isinstance(themes, list)
        or not all(isinstance(theme, str) and theme for theme in themes)
        or len(themes) != len(set(themes))
        or set(themes) != set(artifacts)
    ):
        raise SystemExit("visual manifest themes and artifacts must describe the same appearances")
    for appearance in themes:
        filename = artifacts.get(appearance)
        if not isinstance(filename, str) or not safe_artifact.fullmatch(filename):
            raise SystemExit("visual manifest artifact must be a safe PNG basename")
        if filename in seen_artifacts:
            raise SystemExit("visual manifest artifact names must be unique")
        seen_artifacts.add(filename)
        artifact_rows.append((filename, width, height))

if len(artifact_rows) != expected_count:
    raise SystemExit(
        f"visual manifest expected {expected_count} unique artifacts, found {len(artifact_rows)}"
    )

for filename, width, height in artifact_rows:
    print(f"{filename}\t{width}\t{height}")
PY
}

is_report_root_git_checkout_root() {
  local git_root
  git_root="$(release_git -C "$ROOT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$git_root" && "$git_root" == "$ROOT_DIR" ]]
}

is_production_release_checkout() {
  [[ -e "$ROOT_DIR/.git" ||
    -f "$ROOT_DIR/Package.swift" ||
    -x "$ROOT_DIR/ci/trusted-bin/git" ||
    -f "$ROOT_DIR/script/mcp_source_provenance.sh" ]]
}

resolve_automated_preflight_evidence_path() {
  local evidence_file="$AUTOMATED_PREFLIGHT_EVIDENCE_FILE"

  if [[ -z "$evidence_file" ]]; then
    local default_evidence_path
    default_evidence_path="$(automated_preflight_default_evidence_path)"
    if [[ -f "$default_evidence_path" ]]; then
      printf "%s" "$default_evidence_path"
      return 0
    fi
    printf ""
    return 0
  fi

  if [[ "$evidence_file" == /* ]]; then
    printf "%s" "$evidence_file"
  else
    printf "%s/%s" "$ROOT_DIR" "$evidence_file"
  fi
}

automated_preflight_context_value() {
  local context_label="$1"
  awk -v label="$context_label" '
    index($0, label ":") == 1 {
      value = $0
      sub("^" label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" || true
}

set_automated_preflight_evidence_reason() {
  AUTOMATED_PREFLIGHT_EVIDENCE_REASON="$1"
  AUTOMATED_PREFLIGHT_EVIDENCE_VALID=0
}

validate_automated_preflight_evidence() {
  AUTOMATED_PREFLIGHT_EVIDENCE_VALID=0
  AUTOMATED_PREFLIGHT_EVIDENCE_REASON=""
  AUTOMATED_PREFLIGHT_EVIDENCE_PATH="$(resolve_automated_preflight_evidence_path)"

  if [[ -z "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" ]]; then
    set_automated_preflight_evidence_reason "not provided"
    return 1
  fi

  if [[ ! -f "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" ]]; then
    set_automated_preflight_evidence_reason "file does not exist: ${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
    return 1
  fi

  if ! grep -Fx "Status: passed" "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
    set_automated_preflight_evidence_reason "missing Status: passed"
    return 1
  fi

  if ! grep -Fx "Generated by: script/check_automated_release_preflight.sh" "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
    set_automated_preflight_evidence_reason "missing generator identity"
    return 1
  fi

  local generated_at
  generated_at="$(automated_preflight_context_value "Generated at")"
  if [[ -z "$(tr -d '[:space:]' <<<"$generated_at")" ]]; then
    set_automated_preflight_evidence_reason "missing generated timestamp"
    return 1
  fi
  if ! is_utc_timestamp "$generated_at"; then
    set_automated_preflight_evidence_reason "invalid generated timestamp"
    return 1
  fi
  if is_future_utc_timestamp "$generated_at"; then
    set_automated_preflight_evidence_reason "generated timestamp is in the future"
    return 1
  fi

  if ! grep -Fx "Tracked source tree: clean" "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
    set_automated_preflight_evidence_reason "missing clean tracked source tree marker"
    return 1
  fi

  if grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me)' "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH"; then
    set_automated_preflight_evidence_reason "contains template or placeholder text"
    return 1
  fi

  if grep -F -- '- [ ]' "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
    set_automated_preflight_evidence_reason "contains unchecked checklist markers"
    return 1
  fi

  local evidence_commit expected_commit tracked_status
  evidence_commit="$(automated_preflight_context_value "Source commit")"
  expected_commit="$(source_commit)"
  if [[ -z "$(tr -d '[:space:]' <<<"$evidence_commit")" ]]; then
    set_automated_preflight_evidence_reason "missing source commit"
    return 1
  fi
  if is_production_release_checkout && [[ "$expected_commit" == "unknown" ]]; then
    set_automated_preflight_evidence_reason "current source commit could not be resolved"
    return 1
  fi
  if [[ "$expected_commit" != "unknown" && "$evidence_commit" != "$expected_commit" ]]; then
    set_automated_preflight_evidence_reason "source commit mismatch: expected $expected_commit"
    return 1
  fi

  if is_production_release_checkout; then
    if ! is_report_root_git_checkout_root; then
      set_automated_preflight_evidence_reason "release checkout Git root could not be verified"
      return 1
    fi
    tracked_status="$(tracked_source_tree_status)"
    if [[ "$tracked_status" != "clean" ]]; then
      set_automated_preflight_evidence_reason "current tracked source tree is not clean: $tracked_status"
      return 1
    fi
  fi

  local evidence_app evidence_workspace evidence_scheme evidence_configuration evidence_destination
  evidence_app="$(automated_preflight_context_value "App")"
  if [[ "$evidence_app" != "$EXPECTED_AUTOMATED_PREFLIGHT_APP_NAME" ]]; then
    set_automated_preflight_evidence_reason "app mismatch: expected $EXPECTED_AUTOMATED_PREFLIGHT_APP_NAME"
    return 1
  fi

  evidence_workspace="$(automated_preflight_context_value "Xcode workspace")"
  if [[ "$evidence_workspace" != "$EXPECTED_AUTOMATED_PREFLIGHT_XCODE_WORKSPACE" ]]; then
    set_automated_preflight_evidence_reason "Xcode workspace mismatch: expected $EXPECTED_AUTOMATED_PREFLIGHT_XCODE_WORKSPACE"
    return 1
  fi

  evidence_scheme="$(automated_preflight_context_value "Xcode scheme")"
  if [[ "$evidence_scheme" != "$EXPECTED_AUTOMATED_PREFLIGHT_XCODE_SCHEME" ]]; then
    set_automated_preflight_evidence_reason "Xcode scheme mismatch: expected $EXPECTED_AUTOMATED_PREFLIGHT_XCODE_SCHEME"
    return 1
  fi

  evidence_configuration="$(automated_preflight_context_value "Xcode configuration")"
  if [[ "$evidence_configuration" != "$EXPECTED_AUTOMATED_PREFLIGHT_XCODE_CONFIGURATION" ]]; then
    set_automated_preflight_evidence_reason "Xcode configuration mismatch: expected $EXPECTED_AUTOMATED_PREFLIGHT_XCODE_CONFIGURATION"
    return 1
  fi

  evidence_destination="$(automated_preflight_context_value "Xcode destination")"
  if [[ "$evidence_destination" != "$EXPECTED_AUTOMATED_PREFLIGHT_XCODE_DESTINATION" ]]; then
    set_automated_preflight_evidence_reason "Xcode destination mismatch: expected $EXPECTED_AUTOMATED_PREFLIGHT_XCODE_DESTINATION"
    return 1
  fi

  local required_gate
  for required_gate in "${AUTOMATED_PREFLIGHT_REQUIRED_GATES[@]}"; do
    if ! grep -Fx -- "- $required_gate: passed" "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
      set_automated_preflight_evidence_reason "missing passed gate: $required_gate"
      return 1
    fi
  done

  local runtime_ax_smoke runtime_ax_marker
  runtime_ax_smoke="$(automated_preflight_context_value "Runtime AX smoke")"
  if [[ -z "$(tr -d '[:space:]' <<<"$runtime_ax_smoke")" ]]; then
    set_automated_preflight_evidence_reason "missing runtime AX smoke proof"
    return 1
  fi
  for runtime_ax_marker in \
    "OK: runtime AX smoke visible" \
    "buttons=" \
    "textFields=" \
    "staticTexts=" \
    "unlabeledButtons=0" \
    "genericButtons=0" \
    "crudSignals=8/8" \
    "focusPathSignals=6/6" \
    "destructiveCancelSignals=1/1"; do
    if [[ "$runtime_ax_smoke" != *"$runtime_ax_marker"* ]]; then
      set_automated_preflight_evidence_reason "automated preflight runtime AX smoke missing marker: $runtime_ax_marker"
      return 1
    fi
  done

  local voiceover_candidate_source voiceover_candidate_project voiceover_candidate_database voiceover_candidate_destination
  voiceover_candidate_source="$(automated_preflight_context_value "VoiceOver candidate source commit")"
  if [[ -z "$(tr -d '[:space:]' <<<"$voiceover_candidate_source")" ]]; then
    set_automated_preflight_evidence_reason "missing VoiceOver candidate context: VoiceOver candidate source commit"
    return 1
  fi
  local expected_voiceover_candidate_source
  expected_voiceover_candidate_source="$(manual_release_evidence_source_commit)"
  if [[ "$voiceover_candidate_source" != "$expected_voiceover_candidate_source" ]]; then
    set_automated_preflight_evidence_reason "VoiceOver candidate source commit mismatch: expected $expected_voiceover_candidate_source"
    return 1
  fi

  voiceover_candidate_project="$(automated_preflight_context_value "VoiceOver candidate project ID")"
  if [[ -z "$(tr -d '[:space:]' <<<"$voiceover_candidate_project")" ]]; then
    set_automated_preflight_evidence_reason "missing VoiceOver candidate context: VoiceOver candidate project ID"
    return 1
  fi

  voiceover_candidate_database="$(automated_preflight_context_value "VoiceOver candidate database")"
  if [[ -z "$(tr -d '[:space:]' <<<"$voiceover_candidate_database")" ]]; then
    set_automated_preflight_evidence_reason "missing VoiceOver candidate context: VoiceOver candidate database"
    return 1
  fi

  voiceover_candidate_destination="$(automated_preflight_context_value "VoiceOver candidate selected destination")"
  if [[ -z "$(tr -d '[:space:]' <<<"$voiceover_candidate_destination")" ]]; then
    set_automated_preflight_evidence_reason "missing VoiceOver candidate context: VoiceOver candidate selected destination"
    return 1
  fi
  if [[ "$voiceover_candidate_destination" != "project:$voiceover_candidate_project" ]]; then
    set_automated_preflight_evidence_reason "VoiceOver candidate destination mismatch: expected project:$voiceover_candidate_project"
    return 1
  fi

  if ! grep -Fx -- "- This does not mark the release ready." "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
    set_automated_preflight_evidence_reason "missing release-readiness boundary"
    return 1
  fi

  for manual_boundary in \
    "- Manual VoiceOver evidence remains separate." \
    "- Competitor hands-on evidence remains separate." \
    "- Developer ID signing, notarization, Sparkle, Gatekeeper, and clean-environment evidence remain separate."; do
    if ! grep -Fx -- "$manual_boundary" "$AUTOMATED_PREFLIGHT_EVIDENCE_PATH" >/dev/null; then
      set_automated_preflight_evidence_reason "missing manual boundary: ${manual_boundary#- }"
      return 1
    fi
  done

  AUTOMATED_PREFLIGHT_EVIDENCE_VALID=1
  return 0
}

automated_preflight_evidence_covers() {
  [[ "$AUTOMATED_PREFLIGHT_EVIDENCE_VALID" -eq 1 ]]
}

printf "Suisui release readiness report\n"

if [[ "$AUTOMATED_PROOF_GATES" != "0" && "$AUTOMATED_PROOF_GATES" != "1" ]]; then
  blocker "SUISUI_AUTOMATED_PROOF_GATES must be 0 or 1"
fi

section "Runtime mock/fake/fixture scan"
if ! command -v rg >/dev/null 2>&1; then
  blocker "rg is required for source scanning"
else
  missing_runtime_source=0
  source_scan_dirs=("${RUNTIME_SOURCE_DIRS[@]}")
  for source_dir in "${RUNTIME_SOURCE_DIRS[@]}"; do
    if [[ ! -d "$source_dir" ]]; then
      blocker "missing runtime source directory: ${source_dir#"$ROOT_DIR/"}"
      missing_runtime_source=1
    fi
  done
  for source_dir in "${OPTIONAL_PRODUCT_SOURCE_DIRS[@]}"; do
    if [[ -d "$source_dir" ]]; then
      source_scan_dirs+=("$source_dir")
    fi
  done

  if [[ "$missing_runtime_source" -eq 0 ]]; then
    set +e
    scan_output="$(rg -n "$MOCK_PATTERN" "${source_scan_dirs[@]}" 2>&1)"
    scan_status=$?
    set -e

    case "$scan_status" in
      0)
        printf "%s\n" "$scan_output"
        blocker "runtime source contains mock/fake/fixture/demo/test-only markers"
        ;;
      1)
        relative_scan_dirs=()
        for source_dir in "${source_scan_dirs[@]}"; do
          relative_scan_dirs+=("${source_dir#"$ROOT_DIR/"}")
        done
        printf "OK: no runtime mock/fake/fixture/demo markers in %s\n" "${relative_scan_dirs[*]}"
        ;;
      *)
        if [[ -n "$scan_output" ]]; then
          printf "%s\n" "$scan_output"
        fi
        blocker "runtime mock/fake/fixture scan failed"
        ;;
    esac
  fi
fi

section "Automated preflight evidence"
if validate_automated_preflight_evidence; then
  printf "OK: automated preflight evidence covers current commit and all local proof gates (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
elif [[ -z "$AUTOMATED_PREFLIGHT_EVIDENCE_FILE" && "$AUTOMATED_PREFLIGHT_EVIDENCE_REASON" == "not provided" ]]; then
  printf "INFO: no automated preflight evidence file provided or discovered at %s; local proof gates must run in this report or remain blockers.\n" "$(automated_preflight_default_relative_path)"
else
  blocker "automated preflight evidence is invalid: $AUTOMATED_PREFLIGHT_EVIDENCE_REASON"
fi

section "Quality status dashboard"
quality_status_script="$ROOT_DIR/$QUALITY_STATUS_RELATIVE"
if [[ ! -x "$quality_status_script" ]]; then
  blocker "missing quality status dashboard helper: $QUALITY_STATUS_RELATIVE"
else
  printf "INFO: %s is a quality triage aid, not release evidence; use it before readiness to classify lightweight PR gate, focused tests, runtime smoke, visual smoke, and manual evidence gaps.\n" "$QUALITY_STATUS_RELATIVE"
fi

section "Release CI preflight"
release_ci_preflight_script="$ROOT_DIR/$RELEASE_CI_PREFLIGHT_RELATIVE"
if [[ "$RELEASE_CI_PREFLIGHT" != "0" && "$RELEASE_CI_PREFLIGHT" != "1" ]]; then
  blocker "SUISUI_RELEASE_CI_PREFLIGHT must be 0 or 1"
elif [[ "$RELEASE_CI_PREFLIGHT" == "1" ]]; then
  if [[ ! -x "$release_ci_preflight_script" ]]; then
    blocker "missing executable release CI preflight: $RELEASE_CI_PREFLIGHT_RELATIVE"
  else
    set +e
    release_ci_preflight_output="$("$release_ci_preflight_script" 2>&1)"
    release_ci_preflight_status=$?
    set -e

    if [[ -n "$release_ci_preflight_output" ]]; then
      printf "%s\n" "$release_ci_preflight_output"
    fi

    if [[ "$release_ci_preflight_status" -ne 0 ]]; then
      blocker "release CI preflight failed"
    else
      printf "OK: release CI preflight passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Release CI"; then
  printf "OK: release CI preflight covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: release CI preflight skipped; set SUISUI_RELEASE_CI_PREFLIGHT=1 to run %s inside this report.\n" "$RELEASE_CI_PREFLIGHT_RELATIVE"
  blocker "release CI preflight was not run"
fi

section "Local CRUD smoke"
local_crud_smoke_script="$ROOT_DIR/$LOCAL_CRUD_SMOKE_RELATIVE"
if [[ "$LOCAL_CRUD_SMOKE" != "0" && "$LOCAL_CRUD_SMOKE" != "1" ]]; then
  blocker "SUISUI_LOCAL_CRUD_SMOKE must be 0 or 1"
elif [[ "$LOCAL_CRUD_SMOKE" == "1" ]]; then
  if [[ ! -x "$local_crud_smoke_script" ]]; then
    blocker "missing executable local CRUD smoke: $LOCAL_CRUD_SMOKE_RELATIVE"
  else
    set +e
    local_crud_smoke_output="$("$local_crud_smoke_script" 2>&1)"
    local_crud_smoke_status=$?
    set -e

    if [[ -n "$local_crud_smoke_output" ]]; then
      printf "%s\n" "$local_crud_smoke_output"
    fi

    if [[ "$local_crud_smoke_status" -ne 0 ]]; then
      blocker "local CRUD smoke failed"
    else
      printf "OK: local CRUD smoke passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Local CRUD smoke"; then
  printf "OK: local CRUD smoke covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: local CRUD smoke skipped; set SUISUI_LOCAL_CRUD_SMOKE=1 to run %s inside this report.\n" "$LOCAL_CRUD_SMOKE_RELATIVE"
  blocker "local CRUD smoke was not run"
fi

section "Runtime accessible CRUD smoke"
runtime_accessible_crud_smoke_script="$ROOT_DIR/$RUNTIME_ACCESSIBLE_CRUD_SMOKE_RELATIVE"
if [[ "$RUNTIME_ACCESSIBLE_CRUD_SMOKE" != "0" && "$RUNTIME_ACCESSIBLE_CRUD_SMOKE" != "1" ]]; then
  blocker "SUISUI_RUNTIME_ACCESSIBLE_CRUD_SMOKE must be 0 or 1"
elif [[ "$RUNTIME_ACCESSIBLE_CRUD_SMOKE" == "1" ]]; then
  if [[ ! -x "$runtime_accessible_crud_smoke_script" ]]; then
    blocker "missing executable runtime accessible CRUD smoke: $RUNTIME_ACCESSIBLE_CRUD_SMOKE_RELATIVE"
  else
    set +e
    runtime_accessible_crud_smoke_output="$("$runtime_accessible_crud_smoke_script" 2>&1)"
    runtime_accessible_crud_smoke_status=$?
    set -e

    if [[ -n "$runtime_accessible_crud_smoke_output" ]]; then
      printf "%s\n" "$runtime_accessible_crud_smoke_output"
    fi

    if [[ "$runtime_accessible_crud_smoke_status" -ne 0 ]]; then
      blocker "runtime accessible CRUD smoke failed"
    else
      printf "OK: runtime accessible CRUD smoke passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Runtime accessible CRUD smoke"; then
  printf "OK: runtime accessible CRUD smoke covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: runtime accessible CRUD smoke skipped; set SUISUI_RUNTIME_ACCESSIBLE_CRUD_SMOKE=1 to run %s against the visible app and isolated SQLite database.\n" "$RUNTIME_ACCESSIBLE_CRUD_SMOKE_RELATIVE"
  blocker "runtime accessible CRUD smoke was not run"
fi

section "Layout stability smoke"
layout_stability_smoke_script="$ROOT_DIR/$LAYOUT_STABILITY_SMOKE_RELATIVE"
if [[ "$LAYOUT_STABILITY_SMOKE" != "0" && "$LAYOUT_STABILITY_SMOKE" != "1" ]]; then
  blocker "SUISUI_LAYOUT_STABILITY_SMOKE must be 0 or 1"
elif [[ "$LAYOUT_STABILITY_SMOKE" == "1" ]]; then
  if [[ ! -x "$layout_stability_smoke_script" ]]; then
    blocker "missing executable layout stability smoke: $LAYOUT_STABILITY_SMOKE_RELATIVE"
  else
    set +e
    layout_stability_smoke_output="$("$layout_stability_smoke_script" 2>&1)"
    layout_stability_smoke_status=$?
    set -e

    if [[ -n "$layout_stability_smoke_output" ]]; then
      printf "%s\n" "$layout_stability_smoke_output"
    fi

    if [[ "$layout_stability_smoke_status" -ne 0 ]]; then
      blocker "layout stability smoke failed"
    else
      printf "OK: layout stability smoke passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Layout stability smoke"; then
  printf "OK: layout stability smoke covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: layout stability smoke skipped; set SUISUI_LAYOUT_STABILITY_SMOKE=1 to run %s against the Project Board frame stability harness.\n" "$LAYOUT_STABILITY_SMOKE_RELATIVE"
  blocker "layout stability smoke was not run"
fi

section "Release Xcode preflight"
xcode_workspace="$ROOT_DIR/$XCODE_WORKSPACE_RELATIVE"
if [[ "$RELEASE_XCODE_PREFLIGHT" != "0" && "$RELEASE_XCODE_PREFLIGHT" != "1" ]]; then
  blocker "SUISUI_RELEASE_XCODE_PREFLIGHT must be 0 or 1"
elif [[ "$RELEASE_XCODE_PREFLIGHT" == "1" ]]; then
  if ! command -v xcodebuild >/dev/null 2>&1; then
    blocker "xcodebuild is required for release Xcode preflight"
  elif [[ ! -d "$xcode_workspace" ]]; then
    blocker "missing SwiftPM Xcode workspace: $XCODE_WORKSPACE_RELATIVE"
  else
    set +e
    release_xcode_preflight_output="$(
      xcodebuild \
        -workspace "$xcode_workspace" \
        -scheme "$XCODE_SCHEME" \
        -configuration "$XCODE_CONFIGURATION" \
        -destination "$XCODE_DESTINATION" \
        build 2>&1
    )"
    release_xcode_preflight_status=$?
    set -e

    if [[ -n "$release_xcode_preflight_output" ]]; then
      printf "%s\n" "$release_xcode_preflight_output"
    fi

    if [[ "$release_xcode_preflight_status" -ne 0 ]]; then
      blocker "release Xcode preflight failed"
    else
      printf "OK: release Xcode preflight passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Xcode build preflight"; then
  printf "OK: release Xcode preflight covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: release Xcode preflight skipped; set SUISUI_RELEASE_XCODE_PREFLIGHT=1 to run xcodebuild against %s.\n" "$XCODE_WORKSPACE_RELATIVE"
  blocker "release Xcode preflight was not run"
fi

section "Release launch preflight"
release_launch_preflight_script="$ROOT_DIR/$RELEASE_LAUNCH_PREFLIGHT_RELATIVE"
if [[ "$RELEASE_LAUNCH_PREFLIGHT" != "0" && "$RELEASE_LAUNCH_PREFLIGHT" != "1" ]]; then
  blocker "SUISUI_RELEASE_LAUNCH_PREFLIGHT must be 0 or 1"
elif [[ "$RELEASE_LAUNCH_PREFLIGHT" == "1" ]]; then
  if [[ ! -x "$release_launch_preflight_script" ]]; then
    blocker "missing executable release launch preflight: $RELEASE_LAUNCH_PREFLIGHT_RELATIVE"
  else
    set +e
    release_launch_preflight_output="$("$release_launch_preflight_script" --verify 2>&1)"
    release_launch_preflight_status=$?
    set -e

    if [[ -n "$release_launch_preflight_output" ]]; then
      printf "%s\n" "$release_launch_preflight_output"
    fi

    if [[ "$release_launch_preflight_status" -ne 0 ]]; then
      blocker "release launch preflight failed"
    else
      printf "OK: release launch preflight passed\n"
    fi
  fi
elif automated_preflight_evidence_covers "Launch preflight"; then
  printf "OK: release launch preflight covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
else
  printf "INFO: release launch preflight skipped; set SUISUI_RELEASE_LAUNCH_PREFLIGHT=1 to run %s --verify inside this report.\n" "$RELEASE_LAUNCH_PREFLIGHT_RELATIVE"
  blocker "release launch preflight was not run"
fi

section "Manual unblocker runbook freshness"
check_manual_unblocker_runbook_freshness

section "Phase checklist blockers"
phase_implementation_unchecked=""
phase_manual_unchecked=""
phase_manual_review_unchecked=""
if [[ -d "$ROOT_DIR/tasks" ]]; then
  while IFS= read -r phase_file; do
    phase_name="$(basename "$phase_file")"
    case "$phase_name" in
      Phase[0-9].md|Phase[0-9]-*.md|Phase10.md|Phase10-*.md|Phase11.md|Phase11-*.md)
        unchecked_items="$(rg -n --with-filename -- "- \\[ \\]" "$phase_file" || true)"
        if [[ -n "$unchecked_items" ]]; then
          while IFS= read -r unchecked_item; do
            if is_manual_phase_gate "$unchecked_item"; then
              phase_manual_unchecked="$(append_line "$phase_manual_unchecked" "$unchecked_item")"
            else
              phase_implementation_unchecked="$(append_line "$phase_implementation_unchecked" "$unchecked_item")"
            fi
          done <<<"$unchecked_items"
        fi
        ;;
    esac
  done < <(find "$ROOT_DIR/tasks" -maxdepth 1 -type f -name 'Phase*.md' | sort)
else
  blocker "missing tasks directory"
fi
readme_template_unchecked="$(rg -n -g '*.md' -- "- \\[ \\]" "$ROOT_DIR/tasks/README.md" || true)"

if [[ -n "$phase_implementation_unchecked" ]]; then
  printf "Unchecked implementation phase items:\n"
  printf "%s\n" "$phase_implementation_unchecked"
  blocker "phase checklist still has unchecked implementation tasks"
fi

if [[ -n "$phase_manual_unchecked" ]]; then
  printf "Unchecked manual/release phase gates:\n"
  printf "%s\n" "$phase_manual_unchecked"
  phase_manual_review_unchecked="$(phase_manual_unchecked_manual_review_items)"
  if [[ -n "$phase_manual_review_unchecked" ]]; then
    printf "Unchecked manual review phase gates:\n"
    printf "%s\n" "$phase_manual_review_unchecked"
    blocker "phase checklist still has unchecked manual review gates"
  else
    printf "OK: unchecked manual/release phase gates are routed to evidence lanes\n"
  fi
fi

if [[ -z "$phase_implementation_unchecked" && -z "$phase_manual_unchecked" ]]; then
  printf "OK: no unchecked items in release phase checklists (Phase0-Phase11)\n"
fi

if [[ -n "$readme_template_unchecked" ]]; then
  printf "INFO: tasks/README.md contains unchecked template examples and is not counted as a release blocker.\n"
fi

section "UI screenshot evidence"
ui_evidence_blocker_count=0
ui_blocker() {
  blocker "$1"
  ui_evidence_blocker_count=$((ui_evidence_blocker_count + 1))
}
expected_ui_evidence_source_commit="$(ui_evidence_source_commit)"
expected_ui_evidence_source_commit_full="$(ui_evidence_source_commit_full)"
for visual_evidence_contract in "${UI_VISUAL_EVIDENCE_CONTRACTS[@]}"; do
  IFS='|' read -r \
    locale_name \
    evidence_relative \
    capture_manifest_relative \
    baseline_manifest_relative \
    expected_artifact_root \
    expected_baseline_root \
    expected_locale <<<"$visual_evidence_contract"
  locale_evidence_file="$ROOT_DIR/$evidence_relative"
  capture_manifest_file="$ROOT_DIR/$capture_manifest_relative"
  baseline_manifest_file="$ROOT_DIR/$baseline_manifest_relative"
  locale_blocker_start="$ui_evidence_blocker_count"
  baseline_context_ready=1

  if [[ ! -f "$baseline_manifest_file" || -L "$baseline_manifest_file" ]]; then
    ui_blocker "missing or invalid $locale_name visual baseline manifest: $baseline_manifest_relative"
    baseline_context_ready=0
    baseline_manifest_locale=""
    baseline_manifest_source_commit=""
    baseline_manifest_normal_route=""
    baseline_manifest_time_zone=""
    baseline_manifest_reference_instant=""
  else
    baseline_manifest_locale="$(
      /usr/bin/plutil -extract baselineContext.locale raw -o - "$baseline_manifest_file" 2>/dev/null || true
    )"
    baseline_manifest_source_commit="$(
      /usr/bin/plutil -extract baselineContext.sourceCommit raw -o - "$baseline_manifest_file" 2>/dev/null || true
    )"
    baseline_manifest_normal_route="$(
      /usr/bin/plutil -extract baselineContext.normalRoute raw -o - "$baseline_manifest_file" 2>/dev/null || true
    )"
    baseline_manifest_time_zone="$(
      /usr/bin/plutil -extract baselineContext.timeZoneIdentifier raw -o - "$baseline_manifest_file" 2>/dev/null || true
    )"
    baseline_manifest_reference_instant="$(
      /usr/bin/plutil -extract baselineContext.referenceInstant raw -o - "$baseline_manifest_file" 2>/dev/null || true
    )"
  fi

  if [[ ! -f "$locale_evidence_file" || -L "$locale_evidence_file" ]]; then
    ui_blocker "missing $locale_name UI screenshot evidence file: $evidence_relative"
  else
    if ! grep -F 'Generated with `script/capture_ui_evidence.sh`.' "$locale_evidence_file" >/dev/null; then
      ui_blocker "$locale_name UI screenshot evidence file was not generated by script/capture_ui_evidence.sh"
    fi
    if ! grep -F -- "- Generated at:" "$locale_evidence_file" >/dev/null; then
      ui_blocker "$locale_name UI screenshot evidence is missing generated timestamp"
    fi
    ui_evidence_source_commit_value="$(
      normalize_markdown_context_value "$(markdown_context_value "$locale_evidence_file" "Source commit")"
    )"
    if [[ -z "$ui_evidence_source_commit_value" ]]; then
      ui_blocker "$locale_name UI screenshot evidence is missing source commit"
    elif [[ "$expected_ui_evidence_source_commit" != "unknown" && "$ui_evidence_source_commit_value" != "$expected_ui_evidence_source_commit" ]]; then
      ui_blocker "$locale_name UI screenshot evidence source commit does not match current UI source commit: expected $expected_ui_evidence_source_commit"
    fi
    runtime_context="$(
      normalize_markdown_context_value "$(markdown_context_value "$locale_evidence_file" "Runtime context")"
    )"
    if [[ "$runtime_context" != "locale $expected_locale, "* ]]; then
      ui_blocker "$locale_name UI screenshot evidence locale does not match expected locale $expected_locale"
    fi
    if [[ "$baseline_context_ready" == "1" ]]; then
      expected_runtime_context="locale $baseline_manifest_locale, timezone $baseline_manifest_time_zone, reference instant $baseline_manifest_reference_instant"
      if [[ "$runtime_context" != "$expected_runtime_context" ]]; then
        ui_blocker "$locale_name UI screenshot evidence runtime context does not match visual baseline context"
      fi
    fi
    if [[ "$baseline_context_ready" == "1" \
      && "$baseline_manifest_normal_route" == "normal" \
      ]] && ! grep -F -- "- Launch mode: normal " "$locale_evidence_file" >/dev/null; then
      ui_blocker "$locale_name UI screenshot evidence launch mode does not match visual baseline context"
    fi
  fi

  if [[ ! -f "$capture_manifest_file" || -L "$capture_manifest_file" ]]; then
    ui_blocker "missing or invalid $locale_name visual capture manifest: $capture_manifest_relative"
    continue
  fi
  capture_manifest_source_commit="$(
    /usr/bin/plutil -extract sourceCommit raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_locale="$(
    /usr/bin/plutil -extract locale raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_source_manifest="$(
    /usr/bin/plutil -extract sourceManifest raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_screenshot_directory="$(
    /usr/bin/plutil -extract screenshotDirectory raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_time_zone="$(
    /usr/bin/plutil -extract timeZoneIdentifier raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_reference_instant="$(
    /usr/bin/plutil -extract referenceInstant raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_main_viewport="$(
    /usr/bin/plutil -extract mainViewport raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_settings_viewport="$(
    /usr/bin/plutil -extract settingsViewport raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_voice_command_viewport="$(
    /usr/bin/plutil -extract voiceCommandViewport raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  capture_manifest_comparison="$(
    /usr/bin/plutil -extract comparison raw -o - "$capture_manifest_file" 2>/dev/null || true
  )"
  if [[ -z "$capture_manifest_source_commit" ]]; then
    ui_blocker "$locale_name visual capture manifest is missing source commit"
  elif [[ "$expected_ui_evidence_source_commit_full" != "unknown" && "$capture_manifest_source_commit" != "$expected_ui_evidence_source_commit_full" ]]; then
    ui_blocker "$locale_name visual capture manifest source commit does not match current visual evidence source commit: expected $expected_ui_evidence_source_commit_full"
  fi
  if [[ "$capture_manifest_locale" != "$expected_locale" ]]; then
    ui_blocker "$locale_name visual capture manifest locale does not match expected locale $expected_locale"
  fi
  if [[ "$capture_manifest_source_manifest" != "$baseline_manifest_relative" ]]; then
    ui_blocker "$locale_name visual capture manifest source manifest does not match $baseline_manifest_relative"
  fi
  if [[ "$capture_manifest_screenshot_directory" != "$expected_artifact_root" ]]; then
    ui_blocker "$locale_name visual capture manifest screenshot directory does not match $expected_artifact_root"
  fi
  if [[ "$baseline_context_ready" == "1" \
    && "$capture_manifest_time_zone" != "$baseline_manifest_time_zone" ]]; then
    ui_blocker "$locale_name visual capture manifest time zone does not match visual baseline context"
  fi
  if [[ "$baseline_context_ready" == "1" \
    && "$capture_manifest_reference_instant" != "$baseline_manifest_reference_instant" ]]; then
    ui_blocker "$locale_name visual capture manifest reference instant does not match visual baseline context"
  fi
  if [[ "$capture_manifest_main_viewport" != "$EXPECTED_UI_MAIN_VIEWPORT" \
    || "$capture_manifest_settings_viewport" != "$EXPECTED_UI_SETTINGS_VIEWPORT" \
    || "$capture_manifest_voice_command_viewport" != "$EXPECTED_UI_VOICE_COMMAND_VIEWPORT" ]]; then
    ui_blocker "$locale_name visual capture manifest viewport contract does not match visual baseline contract"
  fi
  if [[ "$capture_manifest_comparison" != "semantic" ]]; then
    ui_blocker "$locale_name visual capture manifest comparison mode must be semantic"
  fi

  if [[ "$baseline_context_ready" != "1" ]]; then
    continue
  fi

  manifest_artifact_root="$(
    /usr/bin/plutil -extract artifactRoot raw -o - "$baseline_manifest_file" 2>/dev/null || true
  )"
  manifest_baseline_root="$(
    /usr/bin/plutil -extract baselineRoot raw -o - "$baseline_manifest_file" 2>/dev/null || true
  )"
  if [[ "$baseline_manifest_locale" != "$expected_locale" ]]; then
    ui_blocker "$locale_name visual baseline manifest locale does not match expected locale $expected_locale"
  fi
  if [[ "$baseline_manifest_normal_route" != "normal" ]]; then
    ui_blocker "$locale_name visual baseline manifest normal route must be normal"
  fi
  if [[ -z "$baseline_manifest_time_zone" || -z "$baseline_manifest_reference_instant" ]]; then
    ui_blocker "$locale_name visual baseline manifest capture context is incomplete"
  fi
  if [[ "$expected_ui_evidence_source_commit_full" != "unknown" \
    && "$baseline_manifest_source_commit" != "$expected_ui_evidence_source_commit_full" ]]; then
    ui_blocker "$locale_name visual baseline manifest source commit does not match current visual evidence source commit: expected $expected_ui_evidence_source_commit_full"
  fi
  if [[ "$manifest_artifact_root" != "$expected_artifact_root" ]]; then
    ui_blocker "$locale_name visual baseline manifest artifact root does not match $expected_artifact_root"
  fi
  if [[ "$manifest_baseline_root" != "$expected_baseline_root" ]]; then
    ui_blocker "$locale_name visual baseline manifest baseline root does not match $expected_baseline_root"
  fi

  artifact_directory="$ROOT_DIR/$expected_artifact_root"
  baseline_directory="$ROOT_DIR/$expected_baseline_root"
  if [[ ! -d "$artifact_directory" || -L "$artifact_directory" ]]; then
    ui_blocker "missing or invalid $locale_name visual artifact directory: $expected_artifact_root"
    continue
  fi
  if [[ ! -d "$baseline_directory" || -L "$baseline_directory" ]]; then
    ui_blocker "missing or invalid $locale_name visual baseline directory: $expected_baseline_root"
    continue
  fi

  artifact_png_count="$(
    find "$artifact_directory" -maxdepth 1 -type f -name '*.png' | wc -l | tr -d '[:space:]'
  )"
  if [[ "$artifact_png_count" != "$EXPECTED_UI_SCREENSHOT_COUNT" ]]; then
    ui_blocker "$locale_name visual evidence has unexpected screenshot coverage: expected $EXPECTED_UI_SCREENSHOT_COUNT, found $artifact_png_count"
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    ui_blocker "python3 is required for manifest-driven UI screenshot validation"
    continue
  fi
  set +e
  artifact_rows="$(visual_manifest_artifact_rows "$baseline_manifest_file" "$EXPECTED_UI_SCREENSHOT_COUNT" 2>&1)"
  artifact_rows_status=$?
  set -e
  if [[ "$artifact_rows_status" -ne 0 ]]; then
    [[ -z "$artifact_rows" ]] || printf "%s\n" "$artifact_rows"
    ui_blocker "$locale_name visual baseline manifest has unexpected screenshot coverage"
    continue
  fi
  for critical_screenshot in "${UI_CRITICAL_SCREENSHOTS[@]}"; do
    if ! awk -F $'\t' -v filename="$critical_screenshot" \
      '$1 == filename { found = 1 } END { exit found ? 0 : 1 }' <<<"$artifact_rows"; then
      ui_blocker "$locale_name visual baseline manifest is missing critical screen: $critical_screenshot"
    fi
  done

  if ! command -v swift >/dev/null 2>&1; then
    ui_blocker "swift is required for UI screenshot content validation"
    continue
  fi

  while IFS=$'\t' read -r screenshot_filename expected_width expected_height; do
    [[ -n "$screenshot_filename" ]] || continue
    screenshot_relative="$expected_artifact_root/$screenshot_filename"
    screenshot_path="$ROOT_DIR/$screenshot_relative"
    baseline_relative="$expected_baseline_root/$screenshot_filename"
    baseline_path="$ROOT_DIR/$baseline_relative"
    baseline_is_valid=1

    if [[ ! -f "$screenshot_path" || -L "$screenshot_path" ]]; then
      ui_blocker "missing or invalid $locale_name UI screenshot file: $screenshot_relative"
      continue
    fi
    if [[ ! -f "$baseline_path" || -L "$baseline_path" ]]; then
      ui_blocker "missing or invalid $locale_name visual baseline file: $baseline_relative"
      baseline_is_valid=0
    fi
    if [[ ! -s "$screenshot_path" ]]; then
      ui_blocker "empty $locale_name UI screenshot file: $screenshot_relative"
      continue
    fi

    screenshot_bytes="$(wc -c <"$screenshot_path" | tr -d '[:space:]')"
    if [[ "$screenshot_bytes" -lt "$UI_SCREENSHOT_MIN_BYTES" ]]; then
      ui_blocker "$locale_name UI screenshot is unexpectedly small ($screenshot_bytes bytes): $screenshot_relative"
      continue
    fi
    if [[ -f "$locale_evidence_file" ]] \
      && ! grep -F "$screenshot_relative" "$locale_evidence_file" >/dev/null; then
      ui_blocker "$locale_name UI screenshot evidence does not reference $screenshot_relative"
    fi

    set +e
    dimensions_output="$(/usr/bin/sips -g pixelWidth -g pixelHeight "$screenshot_path" 2>&1)"
    dimensions_status=$?
    set -e
    if [[ "$dimensions_status" -ne 0 ]]; then
      printf "%s\n" "$dimensions_output"
      ui_blocker "$locale_name UI screenshot dimensions are unreadable: $screenshot_relative"
      continue
    fi
    pixel_width="$(awk '/pixelWidth:/ {print $2}' <<<"$dimensions_output" | tail -1)"
    pixel_height="$(awk '/pixelHeight:/ {print $2}' <<<"$dimensions_output" | tail -1)"
    if [[ ! "$pixel_width" =~ ^[0-9]+$ || ! "$pixel_height" =~ ^[0-9]+$ ]]; then
      ui_blocker "$locale_name UI screenshot dimensions are missing: $screenshot_relative"
      continue
    fi
    if [[ "$pixel_width" -lt "$UI_SCREENSHOT_MIN_WIDTH" \
      || "$pixel_height" -lt "$UI_SCREENSHOT_MIN_HEIGHT" ]]; then
      ui_blocker "$locale_name UI screenshot dimensions are too small (${pixel_width}x${pixel_height}): $screenshot_relative"
      continue
    fi
    if [[ "$pixel_width" != "$expected_width" || "$pixel_height" != "$expected_height" ]]; then
      ui_blocker "$locale_name UI screenshot dimensions do not match manifest viewport (${expected_width}x${expected_height}): $screenshot_relative"
    fi

    set +e
    content_output="$(assert_screenshot_has_visible_content "$screenshot_path" 2>&1)"
    content_status=$?
    set -e
    if [[ "$content_status" -ne 0 ]]; then
      [[ -z "$content_output" ]] || printf "%s\n" "$content_output"
      ui_blocker "$locale_name UI screenshot appears blank or too low contrast: $screenshot_relative"
      continue
    fi

    if [[ "$baseline_is_valid" == "1" ]]; then
      screenshot_hash="$(/usr/bin/shasum -a 256 "$screenshot_path" | awk '{print $1}')"
      baseline_hash="$(/usr/bin/shasum -a 256 "$baseline_path" | awk '{print $1}')"
      if [[ ! "$screenshot_hash" =~ ^[0-9a-f]{64}$ \
        || ! "$baseline_hash" =~ ^[0-9a-f]{64}$ ]]; then
        ui_blocker "$locale_name UI screenshot SHA-256 could not be computed: $screenshot_relative"
        continue
      fi
      if [[ "$screenshot_hash" != "$baseline_hash" ]]; then
        # The accepted contract uses semantic pixel tolerances, so a bytewise
        # difference is evidence for the live visual gate rather than a release
        # blocker by itself. Hashes still make the distinction explicit.
        printf "INFO: %s screenshot differs byte-for-byte from its semantic baseline: %s\n" \
          "$locale_name" \
          "$screenshot_relative"
      fi
    fi

    printf "OK: %s screenshot %s (%sx%s, %s bytes)\n" \
      "$locale_name" \
      "$screenshot_relative" \
      "$pixel_width" \
      "$pixel_height" \
      "$screenshot_bytes"
  done <<<"$artifact_rows"

  if [[ "$ui_evidence_blocker_count" -eq "$locale_blocker_start" ]]; then
    semantic_artifact_directory="$ROOT_DIR/.tmp/release-readiness-visual/$expected_locale"
    set +e
    semantic_comparison_output="$(
      "$ROOT_DIR/script/check_visual_regression_smoke.sh" \
        --manifest "$baseline_manifest_file" \
        --screenshot-dir "$artifact_directory" \
        --baseline-dir "$baseline_directory" \
        --artifact-dir "$semantic_artifact_directory" \
        --current-source-commit "$expected_ui_evidence_source_commit_full" \
        --raster-only 2>&1
    )"
    semantic_comparison_status=$?
    set -e
    [[ -z "$semantic_comparison_output" ]] || printf "%s\n" "$semantic_comparison_output"
    if [[ "$semantic_comparison_status" -ne 0 ]]; then
      ui_blocker "$locale_name checked-in visual evidence semantic comparison failed"
    else
      printf "OK: %s checked-in visual evidence matches semantic baseline thresholds\n" "$locale_name"
    fi
  fi
done
if [[ "$ui_evidence_blocker_count" -gt 0 ]]; then
  printf "NEXT: run script/capture_ui_evidence.sh --doctor, then run script/capture_ui_evidence.sh on a visible macOS session with Screen Recording permission; verify generated Project Board, Inbox voice detail, Projects overview, Schedule, Done, Settings integrations, Appearance, and MCP Settings PNGs before release.\n"
fi

section "VoiceOver accessibility evidence"
voiceover_evidence_file="$ROOT_DIR/$VOICEOVER_EVIDENCE_RELATIVE"
accessibility_preflight_script="$ROOT_DIR/$ACCESSIBILITY_PREFLIGHT_RELATIVE"
voiceover_evidence_blocker_count=0
voiceover_status_passed=0
voiceover_blocker() {
  collect_manual_action_blocker "voiceover" "$1"
  blocker "$1"
  voiceover_evidence_blocker_count=$((voiceover_evidence_blocker_count + 1))
}
voiceover_context_value() {
  local context_label="$1"
  awk -v label="$context_label" '
    index($0, "- " label ":") == 1 {
      value = $0
      sub("^- " label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$voiceover_evidence_file" || true
}
voiceover_note_value() {
  local note_label="$1"
  awk -v label="$note_label" '
    index($0, "- " label ": passed -") == 1 {
      value = $0
      sub("^- " label ": passed -[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$voiceover_evidence_file" || true
}
normalize_voiceover_context_value() {
  local context_value="$1"
  context_value="${context_value//\`/}"
  printf '%s' "$context_value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}
manual_failure_note_value() {
  local evidence_file="$1"
  local note_label="$2"

  awk -v label="$note_label" '
    index($0, "- " label ":") == 1 {
      value = $0
      sub("^- " label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$evidence_file" || true
}
manual_failure_note_has_blocker() {
  local evidence_file="$1"
  local observed
  local compact

  observed="$(manual_failure_note_value "$evidence_file" "Blocker observed")"
  compact="$(tr -d '[:space:]' <<<"$observed")"
  if [[ -z "$compact" ]]; then
    return 1
  fi
  if grep -Eiq '^(none|none\.|none during|none during .+ pass\.?|no blocker|no blockers|n/a|not observed)' <<<"$observed"; then
    return 1
  fi
  return 0
}
manual_failure_follow_up_is_actionable() {
  local evidence_file="$1"
  local follow_up
  local compact

  follow_up="$(manual_failure_note_value "$evidence_file" "Follow-up source/test link")"
  compact="$(tr -d '[:space:]' <<<"$follow_up")"
  if [[ -z "$compact" ]]; then
    return 1
  fi
  if grep -Eiq '^(none|none\.|n/a|tbd|todo|pending|placeholder|not needed|no follow)' <<<"$follow_up"; then
    return 1
  fi
  grep -Eq '(Tests/|script/|docs/(quality|product|release)/|tasks/|https://github\.com/[^[:space:]]+/issues/[0-9]+|#[0-9]+|issue[[:space:]]*#[0-9]+|follow-up issue)' <<<"$follow_up"
}
if [[ ! -x "$accessibility_preflight_script" ]]; then
  voiceover_blocker "missing executable accessibility source preflight: $ACCESSIBILITY_PREFLIGHT_RELATIVE"
else
  if [[ "$ACCESSIBILITY_RUNTIME_PREFLIGHT" != "0" && "$ACCESSIBILITY_RUNTIME_PREFLIGHT" != "1" ]]; then
    voiceover_blocker "SUISUI_ACCESSIBILITY_RUNTIME_PREFLIGHT must be 0 or 1"
  fi

  set +e
  accessibility_preflight_output="$("$accessibility_preflight_script" --source-only 2>&1)"
  accessibility_preflight_status=$?
  set -e

  if [[ "$accessibility_preflight_status" -ne 0 ]]; then
    if [[ -n "$accessibility_preflight_output" ]]; then
      printf "%s\n" "$accessibility_preflight_output"
    fi
    voiceover_blocker "accessibility source preflight failed"
  else
    printf "%s\n" "$accessibility_preflight_output"
  fi

  if [[ "$ACCESSIBILITY_RUNTIME_PREFLIGHT" == "1" ]]; then
    set +e
    accessibility_runtime_preflight_output="$("$accessibility_preflight_script" --runtime --skip-source-anchors 2>&1)"
    accessibility_runtime_preflight_status=$?
    set -e
    accessibility_runtime_preflight_report_output="$(
      printf "%s\n" "$accessibility_runtime_preflight_output" |
        grep -Fxv "This is not a substitute for the manual VoiceOver pass." || true
    )"

    if [[ "$accessibility_runtime_preflight_status" -ne 0 ]]; then
      if [[ -n "$accessibility_runtime_preflight_report_output" ]]; then
        printf "%s\n" "$accessibility_runtime_preflight_report_output"
      fi
      voiceover_blocker "accessibility runtime preflight failed"
    else
      if [[ -n "$accessibility_runtime_preflight_report_output" ]]; then
        printf "%s\n" "$accessibility_runtime_preflight_report_output"
      fi
    fi
  elif automated_preflight_evidence_covers "Runtime accessibility preflight"; then
    printf "OK: accessibility runtime preflight covered by automated preflight evidence (%s)\n" "${AUTOMATED_PREFLIGHT_EVIDENCE_PATH#"$ROOT_DIR/"}"
  else
    printf "INFO: accessibility runtime preflight skipped; set SUISUI_ACCESSIBILITY_RUNTIME_PREFLIGHT=1 to include the visible AX smoke check.\n"
    blocker "accessibility runtime preflight was not run"
  fi
fi
if [[ ! -f "$voiceover_evidence_file" ]]; then
  voiceover_blocker "missing VoiceOver accessibility evidence file: $VOICEOVER_EVIDENCE_RELATIVE"
else
  grep -Fx "Status: passed" "$voiceover_evidence_file" >/dev/null && voiceover_status_passed=1
  for required_marker in "${VOICEOVER_REQUIRED_MARKERS[@]}"; do
    if [[ "$required_marker" == "Status: passed" ]]; then
      marker_present=0
      grep -Fx "Status: passed" "$voiceover_evidence_file" >/dev/null && marker_present=1
    else
      marker_present=0
      grep -F "$required_marker" "$voiceover_evidence_file" >/dev/null && marker_present=1
    fi

    if [[ "$marker_present" -ne 1 ]]; then
      case "$required_marker" in
        "Status: passed")
          voiceover_blocker "VoiceOver accessibility evidence is not marked passed"
          ;;
        *)
          voiceover_blocker "VoiceOver accessibility evidence is missing marker: $required_marker"
          ;;
      esac
    fi
  done

  if grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me)' "$voiceover_evidence_file"; then
    voiceover_blocker "VoiceOver accessibility evidence still contains pending/template/placeholder text"
  fi
  if grep -F -- '- [ ]' "$voiceover_evidence_file" >/dev/null; then
    voiceover_blocker "VoiceOver accessibility evidence still contains unchecked checklist markers"
  fi

  for context_label in "${VOICEOVER_REQUIRED_CONTEXT_LABELS[@]}"; do
    context_value="$(voiceover_context_value "$context_label")"
    compact_context_value="$(tr -d '[:space:]' <<<"$context_value")"

    if [[ -z "$compact_context_value" ]]; then
      voiceover_blocker "VoiceOver accessibility evidence missing release context: $context_label"
      continue
    fi

    has_template_context=0
    grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me|signed or release-candidate|VoiceOver/keyboard/device details|VoiceOver / keyboard / device details|macOS version.*hardware.*VoiceOver input method.*clean user|manual pass environment|accessibility environment)' <<<"$context_value" && has_template_context=1
    [[ "$context_label" == "macOS version" ]] && is_placeholder_macos_version "$context_value" && has_template_context=1
    [[ "$context_label" == "Checked by" ]] && is_placeholder_checked_by "$context_value" && has_template_context=1
    if [[ "$has_template_context" -eq 1 ]]; then
      voiceover_blocker "VoiceOver accessibility evidence has template release context: $context_label"
    fi

    if [[ "$context_label" == "Check date" ]] && ! is_iso_date "$context_value"; then
      voiceover_blocker "VoiceOver accessibility evidence has invalid release context date: $context_label"
    elif [[ "$context_label" == "Check date" ]] && is_future_date "$context_value"; then
      voiceover_blocker "VoiceOver accessibility evidence has future release context date: $context_label"
    fi

    if [[ "$context_label" == "Runtime AX smoke" ]]; then
      for runtime_marker in "OK: runtime AX smoke visible" "buttons=" "textFields=" "staticTexts=" "unlabeledButtons=0" "genericButtons=0" "crudSignals=8/8" "focusPathSignals=6/6" "destructiveCancelSignals=1/1"; do
        if ! grep -F "$runtime_marker" <<<"$context_value" >/dev/null; then
          voiceover_blocker "VoiceOver accessibility evidence runtime AX smoke missing marker: $runtime_marker"
        fi
      done
    fi
  done

  for note_label in "${VOICEOVER_REQUIRED_NOTE_LABELS[@]}"; do
    note_value="$(voiceover_note_value "$note_label")"
    compact_note_value="$(tr -d '[:space:]' <<<"$note_value")"

    if [[ -z "$compact_note_value" ]]; then
      voiceover_blocker "VoiceOver accessibility evidence missing concrete focus note: $note_label"
      continue
    fi

    if grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me)' <<<"$note_value"; then
      voiceover_blocker "VoiceOver accessibility evidence has template focus note: $note_label"
    elif is_boilerplate_voiceover_note "$note_value"; then
      voiceover_blocker "VoiceOver accessibility evidence has boilerplate focus note: $note_label"
    fi

    if [[ "$note_label" == "Task content execution" ]] &&
      ! voiceover_task_content_execution_note_covers_receipt "$note_value"; then
      voiceover_blocker "VoiceOver accessibility evidence Task content execution note must mention the redacted receipt, reviewed title, and reviewed detail"
    fi

    if [[ "$note_label" == "Inbox voice triage" ]] &&
      ! voiceover_inbox_voice_triage_note_covers_p0 "$note_value"; then
      voiceover_blocker "VoiceOver accessibility evidence Inbox voice triage note must mention transcript, interpretation, metadata, memo, make task, schedule, review later, project, and triage"
    fi

    if [[ "$note_label" == "Today rail actions" ]] &&
      ! voiceover_today_rail_actions_note_covers_p0 "$note_value"; then
      voiceover_blocker "VoiceOver accessibility evidence Today rail actions note must mention next action, task detail, focus, schedule, edit, subtask, and reminder"
    fi
  done

  if [[ -n "$EXPECTED_VOICEOVER_BUNDLE_IDENTIFIER" ]]; then
    voiceover_bundle_identifier="$(normalize_voiceover_context_value "$(voiceover_context_value "Bundle identifier")")"
    if [[ -n "$voiceover_bundle_identifier" && "$voiceover_bundle_identifier" != "$EXPECTED_VOICEOVER_BUNDLE_IDENTIFIER" ]]; then
      voiceover_blocker "VoiceOver accessibility evidence bundle identifier does not match packaging metadata: expected $EXPECTED_VOICEOVER_BUNDLE_IDENTIFIER"
    fi
  fi

  if [[ -n "$EXPECTED_VOICEOVER_APP_BUILD" ]]; then
    voiceover_app_build="$(normalize_voiceover_context_value "$(voiceover_context_value "App build")")"
    if [[ -n "$voiceover_app_build" && "$voiceover_app_build" != "$EXPECTED_VOICEOVER_APP_BUILD" ]]; then
      voiceover_blocker "VoiceOver accessibility evidence app build does not match packaging metadata: expected $EXPECTED_VOICEOVER_APP_BUILD"
    fi
  fi

  if [[ "$voiceover_status_passed" -eq 1 ]]; then
    if ! grep -Fx "$VOICEOVER_GENERATOR_MARKER" "$voiceover_evidence_file" >/dev/null; then
      voiceover_blocker "VoiceOver accessibility evidence was not generated by script/create_voiceover_evidence.sh"
    fi

    expected_source_commit="$(manual_release_evidence_source_commit)"
    voiceover_source_commit="$(normalize_voiceover_context_value "$(voiceover_context_value "Source commit")")"
    if [[ -n "$voiceover_source_commit" && "$voiceover_source_commit" != "$expected_source_commit" ]]; then
      voiceover_blocker "VoiceOver accessibility evidence source commit does not match current release-candidate source commit: expected $expected_source_commit"
    fi
  fi

  if manual_failure_note_has_blocker "$voiceover_evidence_file" && ! manual_failure_follow_up_is_actionable "$voiceover_evidence_file"; then
    voiceover_blocker "VoiceOver accessibility evidence manual failure note lacks linked regression test or follow-up issue"
  fi
fi
if [[ "$voiceover_evidence_blocker_count" -gt 0 ]]; then
  printf "NEXT: replace docs/release/evidence/accessibility-voiceover.md with a real VoiceOver pass by running ./script/create_voiceover_evidence.sh --passed with complete release-candidate context, --capture-runtime-ax-smoke, complete focus-path notes, Inbox voice triage, Today rail actions, and no pending/template/unchecked markers; the generated evidence must include the runtime AX smoke OK line with unlabeledButtons=0, genericButtons=0, crudSignals=8/8, focusPathSignals=6/6, and destructiveCancelSignals=1/1. Task content execution note must mention the redacted receipt, reviewed title, and reviewed detail. Track closeout in %s.\n" "$VOICEOVER_CLOSEOUT_ISSUE_URL"
fi

section "Local voice runtime evidence"
local_voice_evidence_file="$ROOT_DIR/$LOCAL_VOICE_EVIDENCE_RELATIVE"
local_voice_evidence_blocker_count=0

local_voice_blocker() {
  local_voice_evidence_blocker_count=$((local_voice_evidence_blocker_count + 1))
  blocker "$1"
}

local_voice_context_value() {
  markdown_context_value "$local_voice_evidence_file" "$1"
}

normalize_local_voice_context_value() {
  normalize_markdown_context_value "$1"
}

if [[ ! -f "$local_voice_evidence_file" ]]; then
  local_voice_blocker "missing local voice runtime evidence file: $LOCAL_VOICE_EVIDENCE_RELATIVE"
else
  grep -Fx "Status: passed" "$local_voice_evidence_file" >/dev/null && local_voice_status_passed=1 || local_voice_status_passed=0
  for required_marker in "${LOCAL_VOICE_REQUIRED_MARKERS[@]}"; do
    if [[ "$required_marker" == "Status: passed" ]]; then
      if ! grep -Fx "Status: passed" "$local_voice_evidence_file" >/dev/null; then
        local_voice_blocker "local voice runtime evidence is not marked passed"
      fi
    elif ! grep -F "$required_marker" "$local_voice_evidence_file" >/dev/null; then
      local_voice_blocker "local voice runtime evidence is missing marker: $required_marker"
    fi
  done

  if grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me)' "$local_voice_evidence_file"; then
    local_voice_blocker "local voice runtime evidence still contains pending/template/placeholder text"
  fi
  if grep -F -- '- [ ]' "$local_voice_evidence_file" >/dev/null; then
    local_voice_blocker "local voice runtime evidence still contains unchecked checklist markers"
  fi
  if grep -Eiq '(/Users/|/Volumes/|file://)' "$local_voice_evidence_file"; then
    local_voice_blocker "local voice runtime evidence contains local path text"
  fi

  for context_label in "${LOCAL_VOICE_REQUIRED_CONTEXT_LABELS[@]}"; do
    context_value="$(local_voice_context_value "$context_label")"
    compact_context_value="$(tr -d '[:space:]' <<<"$context_value")"
    if [[ -z "$compact_context_value" ]]; then
      local_voice_blocker "local voice runtime evidence missing runtime context: $context_label"
      continue
    fi
    if grep -Eiq '(pending|todo|tbd|placeholder|sample|example|replace me)' <<<"$context_value"; then
      local_voice_blocker "local voice runtime evidence has template runtime context: $context_label"
    fi
    if [[ "$context_label" == "Generated at" && "$context_value" != *T*Z ]]; then
      local_voice_blocker "local voice runtime evidence has invalid generated timestamp"
    fi
    if [[ "$context_label" == "STT expected transcript marker" ]] && is_boilerplate_voiceover_note "$context_value"; then
      local_voice_blocker "local voice runtime evidence has boilerplate STT transcript marker"
    fi
  done

  if [[ "$local_voice_status_passed" -eq 1 ]]; then
    if ! grep -Fx "$LOCAL_VOICE_GENERATOR_MARKER" "$local_voice_evidence_file" >/dev/null; then
      local_voice_blocker "local voice runtime evidence was not generated by script/check_local_voice_runtime_smoke.sh"
    fi

    expected_source_commit="$(local_voice_evidence_source_commit)"
    local_voice_source_commit="$(normalize_local_voice_context_value "$(local_voice_context_value "Source commit")")"
    if [[ -n "$local_voice_source_commit" && "$local_voice_source_commit" != "$expected_source_commit" ]]; then
      local_voice_blocker "local voice runtime evidence source commit does not match current local voice source commit: expected $expected_source_commit"
    fi
  fi

  tts_languages_context="$(normalize_local_voice_context_value "$(local_voice_context_value "TTS languages")")"
  if [[ "$tts_languages_context" != *ja* || "$tts_languages_context" != *en* ]]; then
    local_voice_blocker "local voice runtime evidence must cover both Japanese and English TTS"
  fi
fi
if [[ "$local_voice_evidence_blocker_count" -eq 0 ]]; then
  printf "OK: local voice runtime evidence covers checksum-verified STT and Japanese/English TTS runtime proof\n"
else
  printf "NEXT: run \`SUISUI_LOCAL_VOICE_EVIDENCE_FILE=%s SUISUI_STT_EXPECTED_TRANSCRIPT_CONTAINS=\"<expected words>\" ./script/check_local_voice_runtime_smoke.sh\` with checksum-verified ggml-tiny.bin, whisper-cli, kokoro-v1_0.pth, Kokoro runtime, and a real STT sample WAV; commit the generated evidence only after it is path-redacted and passed.\n" "$LOCAL_VOICE_EVIDENCE_RELATIVE"
fi

section "Competitor hands-on evidence"
competitor_evidence_file="$ROOT_DIR/$COMPETITOR_EVIDENCE_RELATIVE"
competitor_evidence_advisory_count=0
competitor_status_passed=0
competitor_template_pattern='(^|[^[:alnum:]_])(pending|todo|tbd|placeholder|sample|example)([^[:alnum:]_]|$)|replace me|macOS/browser versions|competitor app/account tiers|whether any paid trial'
competitor_advisory() {
  collect_manual_action_blocker "competitor" "$1"
  advisory "$1"
  competitor_evidence_advisory_count=$((competitor_evidence_advisory_count + 1))
}
competitor_context_value() {
  local context_label="$1"
  awk -v label="$context_label" '
    index($0, "- " label ":") == 1 {
      value = $0
      sub("^- " label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$competitor_evidence_file" || true
}
competitor_note_value() {
  local note_label="$1"
  awk -v label="$note_label" '
    index($0, "- " label ": passed -") == 1 {
      value = $0
      sub("^- " label ": passed -[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$competitor_evidence_file" || true
}
competitor_decision_value() {
  local decision_label="$1"
  awk -v label="$decision_label" '
    index($0, "- " label ":") == 1 {
      value = $0
      sub("^- " label ":[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$competitor_evidence_file" || true
}
competitor_benchmark_source_commit() {
  awk '
    index($0, "Source commit:") == 1 {
      value = $0
      sub("^Source commit:[[:space:]]*", "", value)
      print value
      found = 1
      exit
    }
    END {
      if (found != 1) {
        exit 1
      }
    }
  ' "$competitor_benchmark_file" || true
}
competitor_benchmark_file="$ROOT_DIR/$COMPETITOR_BENCHMARK_RELATIVE"
if [[ ! -f "$competitor_evidence_file" ]]; then
  competitor_advisory "missing competitor hands-on evidence file: $COMPETITOR_EVIDENCE_RELATIVE"
else
  grep -Fx "Status: passed" "$competitor_evidence_file" >/dev/null && competitor_status_passed=1
  for required_marker in "${COMPETITOR_REQUIRED_MARKERS[@]}"; do
    if [[ "$required_marker" == "Status: passed" ]]; then
      marker_present=0
      grep -Fx "Status: passed" "$competitor_evidence_file" >/dev/null && marker_present=1
    else
      marker_present=0
      grep -F "$required_marker" "$competitor_evidence_file" >/dev/null && marker_present=1
    fi

    if [[ "$marker_present" -ne 1 ]]; then
      case "$required_marker" in
        "Status: passed")
          competitor_advisory "Competitor hands-on evidence is not marked passed"
          ;;
        *)
          competitor_advisory "Competitor hands-on evidence is missing marker: $required_marker"
          ;;
      esac
    fi
  done

  if grep -Eiq "$competitor_template_pattern" "$competitor_evidence_file"; then
    competitor_advisory "Competitor hands-on evidence still contains pending/template/placeholder text"
  fi
  if grep -F -- '- [ ]' "$competitor_evidence_file" >/dev/null; then
    competitor_advisory "Competitor hands-on evidence still contains unchecked checklist markers"
  fi

  for context_label in "${COMPETITOR_REQUIRED_CONTEXT_LABELS[@]}"; do
    context_value="$(competitor_context_value "$context_label")"
    compact_context_value="$(tr -d '[:space:]' <<<"$context_value")"

    if [[ -z "$compact_context_value" ]]; then
      competitor_advisory "Competitor hands-on evidence missing review context: $context_label"
      continue
    fi

    has_template_context=0
    grep -Eiq "$competitor_template_pattern" <<<"$context_value" && has_template_context=1
    [[ "$context_label" == "Checked by" ]] && is_placeholder_checked_by "$context_value" && has_template_context=1
    if [[ "$has_template_context" -eq 1 ]]; then
      competitor_advisory "Competitor hands-on evidence has template review context: $context_label"
    fi

    if [[ "$context_label" == "Check date" ]] && ! is_iso_date "$context_value"; then
      competitor_advisory "Competitor hands-on evidence has invalid review context date: $context_label"
    elif [[ "$context_label" == "Check date" ]] && is_future_date "$context_value"; then
      competitor_advisory "Competitor hands-on evidence has future review context date: $context_label"
    elif [[ "$context_label" == "Elapsed hands-on time" ]] && ! competitor_hands_on_duration_is_valid "$context_value"; then
      competitor_advisory "Competitor hands-on evidence has invalid elapsed hands-on time"
    fi
  done

  for note_label in "${COMPETITOR_REQUIRED_NOTE_LABELS[@]}"; do
    note_value="$(competitor_note_value "$note_label")"
    compact_note_value="$(tr -d '[:space:]' <<<"$note_value")"

    if [[ -z "$compact_note_value" ]]; then
      competitor_advisory "Competitor hands-on evidence missing concrete note: $note_label"
      continue
    fi

    if grep -Eiq "$competitor_template_pattern" <<<"$note_value"; then
      competitor_advisory "Competitor hands-on evidence has template concrete note: $note_label"
    elif is_boilerplate_competitor_value "$note_value"; then
      competitor_advisory "Competitor hands-on evidence has boilerplate concrete note: $note_label"
    fi
  done

  for decision_label in "${COMPETITOR_REQUIRED_DECISION_LABELS[@]}"; do
    decision_value="$(competitor_decision_value "$decision_label")"
    compact_decision_value="$(tr -d '[:space:]' <<<"$decision_value")"

    if [[ -z "$compact_decision_value" ]]; then
      competitor_advisory "Competitor hands-on evidence missing decision delta: $decision_label"
      continue
    fi

    if grep -Eiq "$competitor_template_pattern" <<<"$decision_value"; then
      competitor_advisory "Competitor hands-on evidence has template decision delta: $decision_label"
    elif is_boilerplate_competitor_value "$decision_value"; then
      competitor_advisory "Competitor hands-on evidence has boilerplate decision delta: $decision_label"
    fi
  done

  if [[ "$competitor_status_passed" -eq 1 ]]; then
    if ! grep -Fx "$COMPETITOR_GENERATOR_MARKER" "$competitor_evidence_file" >/dev/null; then
      competitor_advisory "Competitor hands-on evidence was not generated by script/create_competitor_hands_on_evidence.sh"
    fi

    expected_source_commit="$(manual_release_evidence_source_commit)"
    competitor_source_commit="$(normalize_voiceover_context_value "$(competitor_context_value "Source commit")")"
    if [[ -n "$competitor_source_commit" && "$competitor_source_commit" != "$expected_source_commit" ]]; then
      competitor_advisory "Competitor hands-on evidence source commit does not match current release-candidate source commit: expected $expected_source_commit"
    fi
  fi

  if manual_failure_note_has_blocker "$competitor_evidence_file" && ! manual_failure_follow_up_is_actionable "$competitor_evidence_file"; then
    competitor_advisory "Competitor hands-on evidence manual failure note lacks linked regression test or follow-up issue"
  fi
fi
if [[ ! -f "$competitor_benchmark_file" ]]; then
  competitor_advisory "missing competitor benchmark document: $COMPETITOR_BENCHMARK_RELATIVE"
else
  if [[ "$competitor_status_passed" -eq 1 ]]; then
    expected_source_commit="$(manual_release_evidence_source_commit)"
    competitor_benchmark_commit="$(normalize_voiceover_context_value "$(competitor_benchmark_source_commit)")"
    if [[ -n "$competitor_benchmark_commit" && "$competitor_benchmark_commit" != "$expected_source_commit" ]]; then
      competitor_advisory "Competitor benchmark source commit does not match current release-candidate source commit: expected $expected_source_commit"
    fi
  fi

  if grep -Eiq '(not a full hands-on trial record|release candidate hands-on worksheet|manual evidence to attach after the pass)' "$competitor_benchmark_file"; then
    competitor_advisory "Competitor benchmark still reads as desk research or a hands-on worksheet"
  fi

  for benchmark_marker in "## Hands-On Findings" "Notion" "Todoist" "Linear" "Motion" "Ship / Defer / Reject"; do
    if ! grep -F "$benchmark_marker" "$competitor_benchmark_file" >/dev/null; then
      competitor_advisory "Competitor benchmark missing hands-on marker: $benchmark_marker"
    fi
  done
fi
if [[ "$competitor_evidence_advisory_count" -gt 0 ]]; then
  printf "NEXT: replace docs/release/evidence/competitor-hands-on.md with a real 2-4 hour hands-on pass by running ./script/prepare_release_manual_helpers.sh, filling .tmp/competitor-hands-on/hands-on-worksheet.md and .tmp/competitor-hands-on/competitor-benchmark-pending-%s.md, editing/running .tmp/competitor-hands-on/create-evidence-command.sh after replacing placeholders, or running ./script/create_competitor_hands_on_evidence.sh --passed with complete reviewer/date/source/environment context, complete Notion/Todoist/Linear/Motion notes, Ship/Defer/Reject deltas, --benchmark-output docs/product/competitor-benchmark.md, and no pending/template/unchecked markers; the generator also updates docs/product/competitor-benchmark.md from worksheet/desk research to hands-on findings. Track closeout in %s.\n" "$(manual_release_evidence_source_commit)" "$COMPETITOR_CLOSEOUT_ISSUE_URL"
else
  printf "OK: competitor hands-on evidence covers Notion, Todoist, Linear, Motion, and public alpha scope boundaries\n"
fi

section "MCP Inspector evidence"
mcp_review_file="$ROOT_DIR/$MCP_REVIEW_RELATIVE"
if [[ ! -f "$mcp_review_file" ]]; then
  blocker "missing MCP compliance review: $MCP_REVIEW_RELATIVE"
else
  mcp_review_missing_marker_count=0
  for required_marker in "${MCP_REVIEW_REQUIRED_MARKERS[@]}"; do
    if ! grep -F "$required_marker" "$mcp_review_file" >/dev/null; then
      blocker "MCP compliance review is missing marker: $required_marker"
      mcp_review_missing_marker_count=$((mcp_review_missing_marker_count + 1))
    fi
  done
  if [[ "$mcp_review_missing_marker_count" -eq 0 ]]; then
    printf "OK: MCP compliance review covers legacy baseline, current stable boundary, release subset, and non-host positioning\n"
  fi
fi

mcp_compliance_script="$ROOT_DIR/$MCP_COMPLIANCE_RELATIVE"
if [[ ! -x "$mcp_compliance_script" ]]; then
  blocker "missing executable MCP compliance verifier: $MCP_COMPLIANCE_RELATIVE"
else
  if [[ -L "$ROOT_DIR/.tmp" || ( -e "$ROOT_DIR/.tmp" && ! -d "$ROOT_DIR/.tmp" ) ]]; then
    blocker "unsafe MCP runtime evidence directory: .tmp"
    mcp_runtime_evidence_file=""
  else
    mkdir -p "$ROOT_DIR/.tmp"
    if [[ "$(cd "$ROOT_DIR/.tmp" && pwd -P)" != "$ROOT_DIR/.tmp" ]]; then
      blocker "unsafe MCP runtime evidence directory: .tmp"
      mcp_runtime_evidence_file=""
    else
      mcp_runtime_evidence_file="$(mktemp "$ROOT_DIR/.tmp/mcp-runtime-evidence.XXXXXX.md")"
    fi
  fi
  if [[ -z "$mcp_runtime_evidence_file" ]]; then
    mcp_compliance_status=2
    mcp_compliance_output="MCP compliance verifier skipped because its runtime evidence destination is unsafe"
  else
    set +e
    mcp_compliance_output="$(env \
      -u SUISUI_MCP_INSPECTOR_BIN \
      -u SUISUI_MCP_NPX_BIN \
      SUISUI_MCP_SOURCE_REF=HEAD \
      SUISUI_MCP_EVIDENCE_FILE="$mcp_runtime_evidence_file" \
      "$mcp_compliance_script" 2>&1)"
    mcp_compliance_status=$?
    set -e
  fi

  printf "%s\n" "$mcp_compliance_output"
  if [[ "$mcp_compliance_status" -ne 0 ]]; then
    blocker "MCP compliance verifier failed"
  elif [[ ! -f "$mcp_runtime_evidence_file" ]]; then
    blocker "MCP compliance verifier did not write runtime evidence"
  else
    mcp_runtime_missing_marker_count=0
    for required_marker in "${MCP_EVIDENCE_REQUIRED_MARKERS[@]}"; do
      if ! grep -F "$required_marker" "$mcp_runtime_evidence_file" >/dev/null; then
        blocker "MCP compliance verifier output is missing marker: $required_marker"
        mcp_runtime_missing_marker_count=$((mcp_runtime_missing_marker_count + 1))
      fi
    done
    mcp_runtime_source_commit="$(normalize_markdown_context_value "$(markdown_context_value "$mcp_runtime_evidence_file" "Source commit")")"
    expected_mcp_source_commit="$(mcp_evidence_source_commit)"
    if [[ -z "$mcp_runtime_source_commit" ]]; then
      blocker "MCP compliance verifier output is missing source commit"
      mcp_runtime_missing_marker_count=$((mcp_runtime_missing_marker_count + 1))
    elif [[ "$expected_mcp_source_commit" != "unknown" && "$mcp_runtime_source_commit" != "$expected_mcp_source_commit" ]]; then
      blocker "MCP compliance verifier output source commit does not match current MCP source commit: expected $expected_mcp_source_commit"
      mcp_runtime_missing_marker_count=$((mcp_runtime_missing_marker_count + 1))
    fi
    mcp_runtime_source_content="$(normalize_markdown_context_value "$(markdown_context_value "$mcp_runtime_evidence_file" "Source content")")"
    expected_mcp_source_content="$(mcp_evidence_source_content)"
    if [[ "$expected_mcp_source_content" == "unknown" ]]; then
      blocker "MCP compliance verifier output source content could not be checked for SUISUI_MCP_SOURCE_REF: ${SUISUI_MCP_SOURCE_REF:-HEAD}"
      mcp_runtime_missing_marker_count=$((mcp_runtime_missing_marker_count + 1))
    elif [[ "$expected_mcp_source_content" != "unavailable" && "$mcp_runtime_source_content" != "$expected_mcp_source_content" ]]; then
      blocker "MCP compliance verifier output source content does not match current MCP source content: expected $expected_mcp_source_content"
      mcp_runtime_missing_marker_count=$((mcp_runtime_missing_marker_count + 1))
    fi

    if [[ "$mcp_runtime_missing_marker_count" -eq 0 ]]; then
      printf "OK: MCP compliance verifier passed\n"
    fi
  fi
  rm -f "$mcp_runtime_evidence_file"
fi

mcp_evidence_file="$ROOT_DIR/$MCP_EVIDENCE_RELATIVE"
if [[ ! -f "$mcp_evidence_file" ]]; then
  blocker "missing MCP Inspector evidence file: $MCP_EVIDENCE_RELATIVE"
else
  mcp_missing_marker_count=0
  for required_marker in "${MCP_EVIDENCE_REQUIRED_MARKERS[@]}"; do
    if ! grep -F "$required_marker" "$mcp_evidence_file" >/dev/null; then
      blocker "MCP Inspector evidence is missing marker: $required_marker"
      mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
    fi
  done
  mcp_evidence_source_commit_value="$(normalize_markdown_context_value "$(markdown_context_value "$mcp_evidence_file" "Source commit")")"
  mcp_evidence_source_content_value="$(normalize_markdown_context_value "$(markdown_context_value "$mcp_evidence_file" "Source content")")"
  expected_mcp_source_content="$(mcp_evidence_source_content)"
  # Tracked evidence is generated on a PR branch and then squash-merged, so its
  # source commit can never name a commit on main: freshness is proven by the
  # MCP source content digest and the commit stays as provenance. If the shared
  # helper cannot compute the digest (for example an unresolvable
  # SUISUI_MCP_SOURCE_REF), freshness is unproven and blocks. Only isolated
  # fixtures without the helper fall back to the commit comparison, only for
  # evidence that carries no digest, and an unresolved commit blocks there too.
  if [[ -z "$mcp_evidence_source_commit_value" ]]; then
    blocker "MCP Inspector evidence is missing source commit"
    mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
  elif [[ -z "$mcp_evidence_source_content_value" ]] &&
    grep -Eq '^(- )?Source content:' "$mcp_evidence_file"; then
    # A present-but-empty digest line is malformed evidence, not legacy
    # evidence, so it must not reach the commit fallback below.
    blocker "MCP Inspector evidence source content is empty"
    mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
  elif [[ "$expected_mcp_source_content" == "unknown" ]]; then
    blocker "MCP Inspector evidence source content could not be computed for SUISUI_MCP_SOURCE_REF: ${SUISUI_MCP_SOURCE_REF:-HEAD}"
    mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
  elif [[ "$expected_mcp_source_content" != "unavailable" ]]; then
    if [[ "$mcp_evidence_source_content_value" != "$expected_mcp_source_content" ]]; then
      blocker "MCP Inspector evidence source content does not match current MCP source content: expected $expected_mcp_source_content"
      mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
    fi
  elif [[ -n "$mcp_evidence_source_content_value" ]]; then
    blocker "MCP Inspector evidence source content cannot be verified without script/mcp_source_provenance.sh"
    mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
  else
    expected_mcp_source_commit="$(mcp_evidence_source_commit)"
    if [[ "$expected_mcp_source_commit" == "unknown" ]]; then
      blocker "MCP Inspector evidence source commit could not be resolved for SUISUI_MCP_SOURCE_REF: ${SUISUI_MCP_SOURCE_REF:-HEAD}"
      mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
    elif [[ "$mcp_evidence_source_commit_value" != "$expected_mcp_source_commit" ]]; then
      blocker "MCP Inspector evidence source commit does not match current MCP source commit: expected $expected_mcp_source_commit"
      mcp_missing_marker_count=$((mcp_missing_marker_count + 1))
    fi
  fi
  if [[ "$mcp_missing_marker_count" -eq 0 ]]; then
    printf "OK: MCP Inspector evidence covers legacy baseline, current stable boundary, tools/list, tools/call, and failure taxonomy\n"
  fi
fi

section "Release environment preflight"
set +e
preflight_output="$("$ROOT_DIR/script/verify_release_environment.sh" 2>&1)"
preflight_status=$?
set -e

printf "%s\n" "$preflight_output"
if [[ "$preflight_status" -ne 0 ]]; then
  collect_release_environment_blockers "$preflight_output"
  blocker "release environment preflight did not pass"
  printf "NEXT: run ./script/prepare_release_machine_evidence.sh on the release machine to create the manual release worksheet and evidence command before recording release evidence. Track closeout in %s.\n" "$RELEASE_MACHINE_CLOSEOUT_ISSUE_URL"
  printf "NEXT: complete docs/release/checklist.md release-machine steps: configure packaging/signing.env, packaging/notarization.env, production Sparkle feed/key, signed/notarized app, appcast, and packaging/release-evidence.json; then rerun ./script/release_readiness_report.sh. Track closeout in %s.\n" "$RELEASE_MACHINE_CLOSEOUT_ISSUE_URL"
else
  printf "OK: release environment preflight passed\n"
fi

section "Summary"
set +e
classification_output="$(
  classify_release_readiness_status \
    "$BLOCKER_COUNT" \
    "$ADVISORY_COUNT" \
    "$STRICT_PRODUCT_RESEARCH" 2>&1
)"
classification_status=$?
set -e
release_status="${classification_output#status=}"

case "$release_status:$classification_status" in
  blocked:2)
    write_release_status_json "blocked"
    write_release_actions "blocked"
    if [[ "$BLOCKER_COUNT" -eq 0 && "$STRICT_PRODUCT_RESEARCH" -eq 1 ]]; then
      printf "NOT READY: strict product research mode promoted %d advisory group(s) to blocking status.\n" "$ADVISORY_COUNT"
    else
      printf "NOT READY: %d blocker group(s) and %d advisory group(s) remain.\n" "$BLOCKER_COUNT" "$ADVISORY_COUNT"
    fi
    exit 2
    ;;
  ready_with_advisories:0)
    write_release_status_json "ready_with_advisories"
    write_release_actions "ready_with_advisories"
    printf "READY WITH ADVISORIES: blocking gates passed; %d product research advisory group(s) remain.\n" "$ADVISORY_COUNT"
    ;;
  ready:0)
    write_release_status_json "ready"
    write_release_actions "ready"
    printf "READY: runtime, task checklist, automated proof gates, and release environment gates passed.\n"
    ;;
  *)
    printf "BLOCKER: release readiness classification failed: %s\n" "$classification_output" >&2
    exit 2
    ;;
esac
