#!/usr/bin/env bash
set -euo pipefail

# Interpret stage of the Core Value Loop proof (#617). Drives the normal
# Secretary conversation route (no visual-evidence surface) from typed input to
# `Send for review` and proves the result is a reviewable queue item only:
# nothing is approved, executed, or written to tasks/projects before review.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
METADATA_FILE="$ROOT_DIR/packaging/app_metadata.env"

if [[ ! -f "$METADATA_FILE" ]]; then
  echo "missing metadata file: $METADATA_FILE" >&2
  exit 2
fi

# shellcheck source=/dev/null
source "$METADATA_FILE"

APP_NAME="${APP_NAME:?APP_NAME is required}"
BUNDLE_IDENTIFIER="${BUNDLE_IDENTIFIER:?BUNDLE_IDENTIFIER is required}"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
AX_HELPERS="${AX_HELPERS:-$ROOT_DIR/script/ui_accessibility_smoke_helpers.sh}"
TIMEOUT_SECONDS="${SUISUI_RUNTIME_SECRETARY_REVIEW_TIMEOUT_SECONDS:-35}"
AX_ATTEMPT_SECONDS="${SUISUI_RUNTIME_SECRETARY_REVIEW_AX_ATTEMPT_SECONDS:-5}"
KEEP_DATABASE="${SUISUI_RUNTIME_SECRETARY_REVIEW_KEEP_DATABASE:-0}"
SQLITE3="${SQLITE3:-/usr/bin/sqlite3}"
REVIEW_REQUEST="Create a task called Runtime Secretary Review Smoke."

# shellcheck source=/dev/null
source "$AX_HELPERS"

for value_name in TIMEOUT_SECONDS AX_ATTEMPT_SECONDS; do
  if [[ ! "${!value_name}" =~ ^[0-9]+$ || "${!value_name}" -lt 1 ]]; then
    echo "$value_name must be a positive integer" >&2
    exit 2
  fi
done
if ! command -v "$SQLITE3" >/dev/null 2>&1; then
  echo "BLOCKER: sqlite3 is required for runtime Secretary review smoke" >&2
  exit 2
fi

cd "$ROOT_DIR"
mkdir -p "$ROOT_DIR/.tmp"
tmp_dir="$(mktemp -d "$ROOT_DIR/.tmp/suisui-runtime-secretary-review.XXXXXX")"
database_path="$tmp_dir/Suisui-runtime-secretary-review.sqlite"
settings_suite_name="$BUNDLE_IDENTIFIER.runtime-secretary-review.$(/usr/bin/uuidgen | tr '[:upper:]' '[:lower:]')"
app_launch_pid=""
app_launch_identity=""
app_pid=""
app_identity=""

terminate_app() {
  if [[ -n "$app_pid" ]]; then
    ax_terminate_owned_process "$app_pid" "$APP_BINARY" "$app_identity"
  fi
  if [[ -n "$app_launch_pid" && "$app_launch_pid" != "$app_pid" ]]; then
    ax_terminate_owned_process "$app_launch_pid" "$APP_BINARY" "$app_launch_identity"
  fi
  app_launch_pid=""
  app_pid=""
}

cleanup() {
  terminate_app
  /usr/bin/defaults delete "$settings_suite_name" >/dev/null 2>&1 || true
  if [[ "$KEEP_DATABASE" != "1" ]]; then
    rm -rf "$tmp_dir"
  else
    printf "INFO: kept runtime Secretary review database at %s\n" "$database_path"
  fi
}
trap cleanup EXIT

# Runs one bounded AX helper attempt so a hung Accessibility call cannot stall
# the smoke past its timeout.
run_ax_attempt() {
  local attempt_output="$tmp_dir/ax-attempt.$$.out"
  "$@" >"$attempt_output" 2>&1 &
  local helper_pid=$!
  local attempt_deadline=$((SECONDS + AX_ATTEMPT_SECONDS))
  while kill -0 "$helper_pid" >/dev/null 2>&1; do
    if [[ "$SECONDS" -ge "$attempt_deadline" ]]; then
      kill "$helper_pid" >/dev/null 2>&1 || true
      wait "$helper_pid" >/dev/null 2>&1 || true
      rm -f "$attempt_output"
      return 124
    fi
    sleep 0.1
  done
  local status=0
  wait "$helper_pid" || status=$?
  rm -f "$attempt_output"
  return "$status"
}

retry_ax() {
  local label="$1"
  shift
  local deadline=$((SECONDS + TIMEOUT_SECONDS))
  while true; do
    ax_process_matches_identity "$app_pid" "$APP_BINARY" "$app_identity" || return 1
    if run_ax_attempt "$@"; then
      return 0
    fi
    if [[ "$SECONDS" -ge "$deadline" ]]; then
      echo "BLOCKER: $label" >&2
      return 1
    fi
    sleep 1
  done
}

setConversationInput() {
  retry_ax "failed to set Secretary conversation input" \
    "$tmp_dir/ax-text-input" "$app_pid" "voice-conversation-input" "$1"
  sleep 1
}

waitForSendReviewEnabled() {
  retry_ax "voice-conversation-send-review did not reach enabled=$1" \
    "$tmp_dir/ax-control-state" "$app_pid" "voice-conversation-send-review" "$1"
}

sqlite_scalar() {
  "$SQLITE3" "$database_path" "$1"
}

wait_for_sql_value() {
  local expected="$1" label="$2" query="$3"
  local deadline=$((SECONDS + TIMEOUT_SECONDS))
  local value=""
  while true; do
    value="$(sqlite_scalar "$query" 2>/dev/null || true)"
    [[ "$value" == "$expected" ]] && return 0
    if [[ "$SECONDS" -ge "$deadline" ]]; then
      echo "BLOCKER: $label expected '$expected' but got '${value:-<empty>}'" >&2
      return 1
    fi
    sleep 1
  done
}

verify_sql_value() {
  local expected="$1" label="$2" query="$3"
  local value
  value="$(sqlite_scalar "$query")"
  if [[ "$value" != "$expected" ]]; then
    echo "BLOCKER: $label expected '$expected' but got '${value:-<empty>}'" >&2
    return 1
  fi
}

launch_secretary_conversation() {
  # The evidence variables select Quick Capture/visual fixtures; unsetting
  # them keeps this proof on the normal Secretary conversation route.
  env -u SUISUI_VISUAL_EVIDENCE_REFERENCE_INSTANT \
    -u SUISUI_VISUAL_EVIDENCE_VOICE_SURFACE \
    SUISUI_DISABLE_KEYCHAIN_SECRET_STORE=1 \
    SUISUI_DATABASE_PATH="$database_path" \
    SUISUI_APP_SETTINGS_SUITE_NAME="$settings_suite_name" \
    SUISUI_OPEN_VOICE_COMMAND_ON_LAUNCH=1 \
    SUISUI_LANGUAGE_PREFERENCE=english \
    "$APP_BINARY" -ApplePersistenceIgnoreState YES \
      -AppleLanguages '(en)' -AppleLocale en_US &
  app_launch_pid=$!
  app_launch_identity="$(ax_wait_for_owned_process_identity "$app_launch_pid" "$APP_BINARY" 3)" || {
    echo "BLOCKER: Secretary launch identity could not be established" >&2
    return 1
  }
  app_pid="$(ax_wait_for_owned_app_pid "$app_launch_pid" "$APP_BINARY" "$TIMEOUT_SECONDS")" || {
    echo "BLOCKER: PID-owned Secretary process did not appear" >&2
    return 1
  }
  app_identity="$(ax_wait_for_owned_process_identity "$app_pid" "$APP_BINARY" 3)" || {
    echo "BLOCKER: Secretary process identity could not be established" >&2
    return 1
  }
  ax_wait_for_pid_owned_process "$APP_NAME" "$app_pid" "$TIMEOUT_SECONDS" "$APP_BINARY"
  ax_wait_for_pid_owned_window "$APP_NAME" "$app_pid" "" \
    "$TIMEOUT_SECONDS" "" "$APP_BINARY"
  ax_wait_for_ax_identifier "$APP_NAME" "voice-conversation-composer" \
    "$TIMEOUT_SECONDS" "$ROOT_DIR" "$tmp_dir/secretary-ready.probe" "" "$app_pid"
}

printf "== Runtime Secretary conversation review smoke ==\n"
swiftc "$ROOT_DIR/script/ui_evidence_ax_press_element.swift" -o "$tmp_dir/ax-press-element"
swiftc "$ROOT_DIR/script/ui_evidence_ax_text_input.swift" -o "$tmp_dir/ax-text-input"
swiftc "$ROOT_DIR/script/ui_evidence_ax_control_state.swift" -o "$tmp_dir/ax-control-state"
./script/build_and_run.sh --build-only

if [[ ! -x "$APP_BINARY" ]]; then
  echo "BLOCKER: app binary not found or not executable after build: $APP_BINARY" >&2
  exit 2
fi

launch_secretary_conversation
setConversationInput "   "
waitForSendReviewEnabled false
setConversationInput "$REVIEW_REQUEST"
waitForSendReviewEnabled true
printf "OK: Send for review stayed disabled for whitespace and enabled for a valid request\n"

initial_project_count="$(sqlite_scalar "SELECT count(*) FROM projects;")"
verify_sql_value "0" "queue items before Send for review" "SELECT count(*) FROM assistant_queue_items;"
retry_ax "failed to press voice-conversation-send-review" \
  "$tmp_dir/ax-press-element" "$app_pid" "voice-conversation-send-review"

wait_for_sql_value "1" "Secretary proposal awaiting review" \
  "SELECT count(*) FROM assistant_queue_items WHERE state='waitingReview' AND payload_kind='action_plan' AND approval_json IS NULL;"
verify_sql_value "1" "exactly one queue item after Send for review" "SELECT count(*) FROM assistant_queue_items;"
verify_sql_value "0" "task writes before approval" "SELECT count(*) FROM tasks;"
verify_sql_value "$initial_project_count" "project count unchanged before approval" "SELECT count(*) FROM projects;"
verify_sql_value "0" "review execution before approval" \
  "SELECT count(*) FROM audit_logs WHERE category='review' OR action LIKE 'execution.%';"

printf "OK: Secretary conversation Send for review created one waitingReview item with no writes before approval\n"
