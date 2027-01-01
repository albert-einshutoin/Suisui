#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_REDACT_HELPER="$ROOT_DIR/script/ci_redact_stream.sh"
ARTIFACT_DIR="${SUISUI_SWIFTPM_ARTIFACT_DIR:-$ROOT_DIR/.tmp/ci-artifacts/swiftpm}"
BASELINE_FILE="${SUISUI_SWIFTPM_TEST_BASELINE_FILE:-$ROOT_DIR/config/quality/swiftpm-test-baseline.txt}"
MAX_SKIPPED_FILE="${SUISUI_SWIFTPM_MAX_SKIPPED_FILE:-$ROOT_DIR/config/quality/swiftpm-max-skipped-tests.txt}"
DISCOVERED_TESTS_FILE="$ARTIFACT_DIR/discovered-tests.txt"
DISCOVERY_LOG_FILE="$ARTIFACT_DIR/discovery.log"
TEST_OUTPUT_FILE="$ARTIFACT_DIR/test-output.log"
SUMMARY_FILE="$ARTIFACT_DIR/swiftpm-test-summary.env"
XUNIT_OUTPUT_FILE="$ARTIFACT_DIR/test-results.xml"
LEGACY_SWIFT_TESTING_XUNIT_FILE="$ARTIFACT_DIR/test-results-swift-testing.xml"
RAW_DISCOVERY_LOG=""

if [[ ! -r "$CI_REDACT_HELPER" ]]; then
  echo "missing CI redaction helper: $CI_REDACT_HELPER" >&2
  exit 2
fi
# shellcheck source=ci_redact_stream.sh
source "$CI_REDACT_HELPER"

sanitize_swift_output() {
  ci_redact_stream
}

read_positive_count() {
  local label="$1"
  local value="$2"
  if [[ ! "$value" =~ ^[1-9][0-9]*$ ]]; then
    printf 'BLOCKER: %s must be a positive integer, got %s\n' "$label" "${value:-<empty>}" >&2
    return 1
  fi
  printf '%s\n' "$value"
}

read_nonnegative_count() {
  local label="$1"
  local value="$2"
  if [[ ! "$value" =~ ^[0-9]+$ ]]; then
    printf 'BLOCKER: %s must be a non-negative integer, got %s\n' "$label" "${value:-<empty>}" >&2
    return 1
  fi
  printf '%s\n' "$value"
}

validate_discovered_count() {
  local discovered_test_count="$1"
  local baseline_test_count="$2"

  if [[ ! "$discovered_test_count" =~ ^[1-9][0-9]*$ ]]; then
    printf 'BLOCKER: discovered SwiftPM test count must be positive, got %s\n' \
      "${discovered_test_count:-<empty>}" >&2
    return 1
  fi
  if [[ "$discovered_test_count" -lt "$baseline_test_count" ]]; then
    printf 'BLOCKER: discovered SwiftPM test count %s is below baseline %s\n' \
      "$discovered_test_count" "$baseline_test_count" >&2
    return 1
  fi
}

validate_test_counts() {
  local discovered_test_count="$1"
  local executed_test_count="$2"
  local baseline_test_count="$3"

  validate_discovered_count "$discovered_test_count" "$baseline_test_count" || return 1
  if [[ ! "$executed_test_count" =~ ^[1-9][0-9]*$ ]]; then
    printf 'BLOCKER: executed SwiftPM test count must be positive, got %s\n' \
      "${executed_test_count:-<empty>}" >&2
    return 1
  fi
  if [[ "$executed_test_count" -lt "$baseline_test_count" ]]; then
    printf 'BLOCKER: executed SwiftPM test count %s is below baseline %s\n' \
      "$executed_test_count" "$baseline_test_count" >&2
    return 1
  fi
  if [[ "$executed_test_count" -ne "$discovered_test_count" ]]; then
    printf 'BLOCKER: executed SwiftPM test count %s does not match discovered count %s\n' \
      "$executed_test_count" "$discovered_test_count" >&2
    return 1
  fi
}

validate_skipped_count() {
  local skipped_test_count="$1"
  local max_skipped_test_count="$2"

  if [[ ! "$skipped_test_count" =~ ^[0-9]+$ ]]; then
    printf 'BLOCKER: skipped SwiftPM test count must be non-negative, got %s\n' \
      "${skipped_test_count:-<empty>}" >&2
    return 1
  fi
  if [[ "$skipped_test_count" -gt "$max_skipped_test_count" ]]; then
    printf 'BLOCKER: skipped SwiftPM test count %s exceeds allowed maximum %s\n' \
      "$skipped_test_count" "$max_skipped_test_count" >&2
    return 1
  fi
}

parse_test_counts() {
  # Count each bundle once. The same "Executed" line also follows nested suites.
  awk '
    /^Test Suite \047Selected tests\047 (passed|failed)[ .]/ {
      if ((getline) != 1 || $0 !~ /^[[:space:]]*Executed [0-9]+ tests?, with ([0-9]+ tests? skipped and )?[0-9]+ failures?([ .]|$)/) {
        invalid = 1
        exit
      }
      executed += $2
      if ($7 == "skipped") skipped += $5
      next
    }
    /^[^[:alnum:]]*Test run with [0-9]+ tests?([ .]|$)/ {
      sub(/^[^[:alnum:]]*Test run with /, "")
      executed += $1
    }
    # Swift Testing reports skipped cases individually.
    /^[^[:alnum:]]*Test .* skipped:/ { skipped++ }
    END {
      if (invalid) exit 1
      print executed + 0, skipped + 0
    }
  ' "$1"
}

write_xunit_summary() {
  local status="$1"
  local baseline_test_count="$2"
  local discovered_test_count="$3"
  local executed_test_count="$4"
  local skipped_test_count="$5"
  local max_skipped_test_count="$6"
  local output_file="$7"
  local failure_count=0
  local failure_element=""
  if [[ "$status" != "passed" ]]; then
    failure_count=1
    failure_element='    <failure message="Complete SwiftPM test gate failed; inspect sanitized test-output.log." />'
  fi
  {
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>'
    printf '<testsuite name="Suisui SwiftPM complete suite" tests="1" failures="%s" skipped="0">\n' \
      "$failure_count"
    printf '%s\n' '  <properties>'
    printf '    <property name="baseline_test_count" value="%s" />\n' "$baseline_test_count"
    printf '    <property name="discovered_test_count" value="%s" />\n' "$discovered_test_count"
    printf '    <property name="executed_test_count" value="%s" />\n' "$executed_test_count"
    printf '    <property name="skipped_test_count" value="%s" />\n' "$skipped_test_count"
    printf '    <property name="max_skipped_test_count" value="%s" />\n' "$max_skipped_test_count"
    printf '%s\n' '  </properties>'
    printf '%s\n' '  <testcase classname="Suisui.CI" name="complete-swiftpm-suite">'
    if [[ -n "$failure_element" ]]; then
      printf '%s\n' "$failure_element"
    fi
    printf '%s\n' '  </testcase>'
    printf '%s\n' '</testsuite>'
  } >"$output_file"
}

write_failed_evidence() {
  local baseline_test_count="$1"
  local discovered_test_count="$2"
  local max_skipped_test_count="$3"

  printf 'status=failed\nbaseline_test_count=%s\ndiscovered_test_count=%s\nexecuted_test_count=0\nskipped_test_count=0\nmax_skipped_test_count=%s\n' \
    "$baseline_test_count" \
    "$discovered_test_count" \
    "$max_skipped_test_count" \
    >"$SUMMARY_FILE"
  write_xunit_summary failed \
    "$baseline_test_count" \
    "$discovered_test_count" \
    0 \
    0 \
    "$max_skipped_test_count" \
    "$XUNIT_OUTPUT_FILE"
}

run_fixture_self_tests() {
  local fixture_dir
  local mixed_framework_output
  local sanitized_output
  local sanitized_secret_output
  local sanitized_quoted_secret_output
  local sanitized_provider_output
  local fixture_xunit
  if validate_discovered_count 4 3 >/dev/null 2>&1; then
    printf 'fixture=discovery-above-baseline status=passed\n'
  else
    printf 'fixture=discovery-above-baseline status=unexpected-failure\n' >&2
    return 1
  fi

  if validate_test_counts 3 3 3 >/dev/null 2>&1; then
    printf 'fixture=valid status=passed\n'
  else
    printf 'fixture=valid status=unexpected-failure\n' >&2
    return 1
  fi

  if validate_test_counts 0 0 3 >/dev/null 2>&1; then
    printf 'fixture=zero-target status=unexpected-pass\n' >&2
    return 1
  else
    printf 'fixture=zero-target status=blocked\n'
  fi

  if validate_test_counts 2 2 3 >/dev/null 2>&1; then
    printf 'fixture=below-baseline status=unexpected-pass\n' >&2
    return 1
  else
    printf 'fixture=below-baseline status=blocked\n'
  fi

  if validate_test_counts 4 3 3 >/dev/null 2>&1 || validate_test_counts 4 5 3 >/dev/null 2>&1; then
    printf 'fixture=partial-execution status=unexpected-pass\n' >&2
    return 1
  else
    printf 'fixture=partial-execution status=blocked\n'
  fi

  if validate_test_counts 3 "" 3 >/dev/null 2>&1; then
    printf 'fixture=missing-execution-summary status=unexpected-pass\n' >&2
    return 1
  else
    printf 'fixture=missing-execution-summary status=blocked\n'
  fi

  if validate_skipped_count 6 6 >/dev/null 2>&1; then
    printf 'fixture=expected-skips status=passed\n'
  else
    printf 'fixture=expected-skips status=unexpected-failure\n' >&2
    return 1
  fi

  if validate_skipped_count 7 6 >/dev/null 2>&1; then
    printf 'fixture=skip-growth status=unexpected-pass\n' >&2
    return 1
  else
    printf 'fixture=skip-growth status=blocked\n'
  fi

  fixture_dir="$(mktemp -d "${TMPDIR:-/tmp}/suisui-swiftpm-runner-self-test.XXXXXX")"
  mixed_framework_output="$fixture_dir/mixed-framework-output.log"
  {
    printf '%s\n' "Test Suite 'Selected tests' passed."
    printf '%s\n' 'Executed 3 tests, with 1 test skipped and 0 failures.'
    printf '%s\n' '➜ Test conditionalSwiftTestingCase() skipped: "capability unavailable"'
    printf '%s\n' '✔ Test run with 2 tests in 1 suite passed after 0.001 seconds.'
  } >"$mixed_framework_output"
  if [[ "$(parse_test_counts "$mixed_framework_output")" != "5 2" ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=mixed-framework-counts status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=mixed-framework-counts status=passed\n'

  # Xcode runs each test bundle separately, including its nested suites.
  {
    printf '%s\n' "Test Suite 'ExampleTests' passed."
    printf '%s\n' 'Executed 4 tests, with 2 tests skipped and 0 failures.'
    printf '%s\n' "Test Suite 'Selected tests' passed."
    printf '%s\n' 'Executed 4 tests, with 2 tests skipped and 0 failures.'
    printf '%s\n' '✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.'
  } >>"$mixed_framework_output"
  if [[ "$(parse_test_counts "$mixed_framework_output")" != "9 4" ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=multiple-bundles status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=multiple-bundles status=passed\n'

  printf '%s\n' "Test Suite 'Selected tests' passed." >>"$mixed_framework_output"
  if parse_test_counts "$mixed_framework_output" >/dev/null; then
    rm -rf "$fixture_dir"
    printf 'fixture=incomplete-bundle status=unexpected-pass\n' >&2
    return 1
  fi
  printf 'fixture=incomplete-bundle status=blocked\n'

  sanitized_output="$fixture_dir/sanitized-output.log"
  printf '%s\n' \
    'compiler cache /private/var/folders/ab/cd/T/module.cache' \
    'temporary result /var/tmp/suisui/test-result.json' \
    'fallback result /tmp/suisui/test-result.json' \
    | sanitize_swift_output >"$sanitized_output"
  if grep -Eq '/private/var/folders/|(/var)?/tmp/' "$sanitized_output"; then
    rm -rf "$fixture_dir"
    printf 'fixture=temporary-path-redaction status=invalid\n' >&2
    return 1
  fi
  if [[ "$(grep -c '<temp-path>' "$sanitized_output")" -ne 3 ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=temporary-path-redaction status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=temporary-path-redaction status=passed\n'

  sanitized_secret_output="$fixture_dir/sanitized-secret-output.log"
  printf '%s\n' \
    'GITHUB_TOKEN=github-secret-value' \
    'OPENAI_API_KEY = openai-secret-value' \
    'Password: password-secret-value' \
    'secret = lowercase-secret-value' \
    | sanitize_swift_output >"$sanitized_secret_output"
  if grep -Eq 'github-secret-value|openai-secret-value|password-secret-value|lowercase-secret-value' \
    "$sanitized_secret_output"; then
    rm -rf "$fixture_dir"
    printf 'fixture=secret-assignment-redaction status=invalid\n' >&2
    return 1
  fi
  if [[ "$(grep -c '<redacted>' "$sanitized_secret_output")" -ne 4 ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=secret-assignment-redaction status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=secret-assignment-redaction status=passed\n'

  sanitized_quoted_secret_output="$fixture_dir/sanitized-quoted-secret-output.log"
  printf '%s\n' \
    '{"api_key": "gemini-oauth-secret-value", "refresh_token": "oauth-refresh-secret-value"}' \
    "{'client_secret': 'client-secret-value'}" \
    | sanitize_swift_output >"$sanitized_quoted_secret_output"
  if grep -Eq 'gemini-oauth-secret-value|oauth-refresh-secret-value|client-secret-value' \
    "$sanitized_quoted_secret_output"; then
    rm -rf "$fixture_dir"
    printf 'fixture=quoted-secret-field-redaction status=invalid\n' >&2
    return 1
  fi
  if [[ "$(grep -c '<redacted>' "$sanitized_quoted_secret_output")" -ne 2 ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=quoted-secret-field-redaction status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=quoted-secret-field-redaction status=passed\n'

  sanitized_provider_output="$fixture_dir/sanitized-provider-output.log"
  printf '%s\n' \
    'Authorization: Bearer bearer-provider-value' \
    'Anthropic sk-ant-providerfixture' \
    'GitHub fine-grained github_pat_providerfixture1234' \
    'GitHub classic ghp_providerfixture1234' \
    'Slack xoxb-providerfixture1234' \
    'AWS AKIAABCDEFGHIJKLMNOP' \
    'ordinary risk-assessment and task-completion' \
    | sanitize_swift_output >"$sanitized_provider_output"
  if grep -Eq 'bearer-provider-value|sk-ant-providerfixture|github_pat_providerfixture1234|ghp_providerfixture1234|xoxb-providerfixture1234|AKIAABCDEFGHIJKLMNOP' \
    "$sanitized_provider_output"; then
    rm -rf "$fixture_dir"
    printf 'fixture=provider-token-redaction status=invalid\n' >&2
    return 1
  fi
  if [[ "$(grep -c '<redacted>' "$sanitized_provider_output")" -ne 6 ]]; then
    rm -rf "$fixture_dir"
    printf 'fixture=provider-token-redaction status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=provider-token-redaction status=passed\n'
  if ! grep -q 'ordinary risk-assessment and task-completion' "$sanitized_provider_output"; then
    rm -rf "$fixture_dir"
    printf 'fixture=provider-token-boundary status=invalid\n' >&2
    return 1
  fi
  printf 'fixture=provider-token-boundary status=passed\n'

  fixture_xunit="$fixture_dir/test-results.xml"
  write_xunit_summary passed 3 3 3 0 0 "$fixture_xunit"
  if ! grep -q 'executed_test_count" value="3"' "$fixture_xunit"; then
    rm -rf "$fixture_dir"
    printf 'fixture=xunit-summary status=invalid\n' >&2
    return 1
  fi
  rm -rf "$fixture_dir"
  printf 'fixture=xunit-summary status=passed\n'

  printf 'OK: complete SwiftPM test runner fixture self-tests passed\n'
}

if [[ "${1:-}" == "--self-test" ]]; then
  if [[ $# -ne 1 ]]; then
    echo "usage: $0 [--self-test]" >&2
    exit 2
  fi
  run_fixture_self_tests
  exit 0
fi
if [[ $# -ne 0 ]]; then
  echo "usage: $0 [--self-test]" >&2
  exit 2
fi

mkdir -p "$ARTIFACT_DIR"
rm -f \
  "$DISCOVERED_TESTS_FILE" \
  "$DISCOVERY_LOG_FILE" \
  "$TEST_OUTPUT_FILE" \
  "$SUMMARY_FILE" \
  "$XUNIT_OUTPUT_FILE" \
  "$LEGACY_SWIFT_TESTING_XUNIT_FILE"
RAW_DISCOVERY_LOG="$(mktemp "${TMPDIR:-/tmp}/suisui-swiftpm-discovery.raw.XXXXXX")"
trap 'rm -f "$RAW_DISCOVERY_LOG"' EXIT INT TERM

baseline_test_count="$(read_positive_count \
  "baseline SwiftPM test count" \
  "$(tr -d '[:space:]' <"$BASELINE_FILE" 2>/dev/null || true)")"
max_skipped_test_count="$(read_nonnegative_count \
  "maximum skipped SwiftPM test count" \
  "$(tr -d '[:space:]' <"$MAX_SKIPPED_FILE" 2>/dev/null || true)")"

cd "$ROOT_DIR"

discovery_status=0
set +e
swift test list >"$DISCOVERED_TESTS_FILE" 2>"$RAW_DISCOVERY_LOG"
discovery_status=$?
set -e
sanitize_swift_output <"$RAW_DISCOVERY_LOG" >"$DISCOVERY_LOG_FILE"
rm -f "$RAW_DISCOVERY_LOG"
RAW_DISCOVERY_LOG=""
if [[ "$discovery_status" -ne 0 ]]; then
  write_failed_evidence "$baseline_test_count" 0 "$max_skipped_test_count"
  cat "$DISCOVERY_LOG_FILE" >&2
  printf 'BLOCKER: SwiftPM test discovery failed\n' >&2
  exit "$discovery_status"
fi

discovered_test_count="$(awk 'NF { count += 1 } END { print count + 0 }' "$DISCOVERED_TESTS_FILE")"
if ! validate_discovered_count "$discovered_test_count" "$baseline_test_count" >/dev/null; then
  write_failed_evidence "$baseline_test_count" "$discovered_test_count" "$max_skipped_test_count"
  exit 1
fi

# XCTest resolves unknown test classes across frameworks. Giving the app bundle
# even one Core test ID initializes CNContactStore before the first test. Use
# the build's actual XCTest bundles, without passing IDs between bundles.
run_discovered_tests() {
  local products product bin code status=0
  local -a bundles
  products="$(awk -F '[.]' '
    !NF { next }
    NF < 2 || $1 !~ /^[A-Za-z_][A-Za-z0-9_]*$/ { exit 1 }
    !seen[$1]++ { print $1 }
  ' "$DISCOVERED_TESTS_FILE")" || {
    echo 'BLOCKER: invalid SwiftPM test product in discovery' >&2
    return 1
  }
  # Native SwiftPM combines test modules into SuisuiPackageTests. Swift Build
  # emits one bundle per module. Never infer this from the compiler version
  # or retry a failed test command using the other layout.
  bin="$(swift build --show-bin-path)" || return 1
  if [[ "$bin" != /* || ! -d "$bin" ]]; then
    echo 'BLOCKER: cannot locate SwiftPM test bundles' >&2
    return 1
  fi
  bundles=("$bin"/*.xctest)
  if [[ -d "$bin/SuisuiPackageTests.xctest" ]]; then
    products=SuisuiPackageTests
  fi
  if [[ ${#bundles[@]} -ne $(wc -l <<<"$products") ]]; then
    echo 'BLOCKER: unexpected SwiftPM test bundles' >&2
    return 1
  fi
  while IFS= read -r product; do
    if [[ ! -d "$bin/$product.xctest" ]]; then
      echo 'BLOCKER: missing SwiftPM test bundles' >&2
      return 1
    fi
  done <<<"$products"
  while IFS= read -r product; do
    swift test --skip-build --test-product "$product" --filter '.+' || {
      code=$?
      if [[ "$status" -eq 0 ]]; then status=$code; fi
    }
  done <<<"$products"
  return "$status"
}

test_status=0
test_publication_status=0
test_pipeline_statuses=()
set +e
run_discovered_tests 2>&1 | sanitize_swift_output | tee "$TEST_OUTPUT_FILE"
test_pipeline_statuses=("${PIPESTATUS[@]}")
set -e
test_status="${test_pipeline_statuses[0]}"
if [[ "${test_pipeline_statuses[1]}" -ne 0 ]]; then
  test_publication_status="${test_pipeline_statuses[1]}"
elif [[ "${test_pipeline_statuses[2]}" -ne 0 ]]; then
  test_publication_status="${test_pipeline_statuses[2]}"
fi

if counts="$(parse_test_counts "$TEST_OUTPUT_FILE")"; then
  read -r executed_test_count skipped_test_count <<<"$counts"
else
  # Keep the failure report and the original test or publication exit code.
  printf 'BLOCKER: malformed SwiftPM execution summary\n' >&2
  executed_test_count=0
  skipped_test_count=0
fi
count_status=0
if grep -Eq 'CoreData: error:.*com\.apple\.contactsd\.persistence' "$DISCOVERY_LOG_FILE" "$TEST_OUTPUT_FILE"; then
  printf 'BLOCKER: unexpected Contacts persistence access during SwiftPM tests\n' >&2
  count_status=1
fi
if ! validate_test_counts \
  "$discovered_test_count" \
  "$executed_test_count" \
  "$baseline_test_count" \
  >/dev/null 2>&1; then
  count_status=1
fi
if ! validate_skipped_count "$skipped_test_count" "$max_skipped_test_count" >/dev/null 2>&1; then
  count_status=1
fi
status_label="passed"
if [[ "$test_status" -ne 0 || "$test_publication_status" -ne 0 || "$count_status" -ne 0 ]]; then
  status_label="failed"
fi

printf 'status=%s\nbaseline_test_count=%s\ndiscovered_test_count=%s\nexecuted_test_count=%s\nskipped_test_count=%s\nmax_skipped_test_count=%s\n' \
  "$status_label" \
  "$baseline_test_count" \
  "$discovered_test_count" \
  "${executed_test_count:-0}" \
  "$skipped_test_count" \
  "$max_skipped_test_count" \
  >"$SUMMARY_FILE"
write_xunit_summary \
  "$status_label" \
  "$baseline_test_count" \
  "$discovered_test_count" \
  "${executed_test_count:-0}" \
  "$skipped_test_count" \
  "$max_skipped_test_count" \
  "$XUNIT_OUTPUT_FILE"

if [[ "$test_status" -ne 0 ]]; then
  printf 'BLOCKER: complete SwiftPM test suite failed with exit code %s\n' "$test_status" >&2
  exit "$test_status"
fi
if [[ "$test_publication_status" -ne 0 ]]; then
  printf 'BLOCKER: sanitized SwiftPM evidence publication failed with exit code %s\n' \
    "$test_publication_status" >&2
  exit "$test_publication_status"
fi
if [[ "$count_status" -ne 0 ]]; then
  validate_test_counts "$discovered_test_count" "$executed_test_count" "$baseline_test_count"
  validate_skipped_count "$skipped_test_count" "$max_skipped_test_count"
  exit 1
fi
printf 'OK: complete SwiftPM suite passed (%s discovered, %s executed, %s skipped)\n' \
  "$discovered_test_count" "$executed_test_count" "$skipped_test_count"
