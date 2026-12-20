#!/usr/bin/env bash
# Regression tests for the lab scripts. No cluster needed: kubectl is faked by
# tests/mocks/kubectl. Each case runs with its own HOME and mock state.
#
# Usage: tests/run.sh [pattern]     (runs tests/cases/*<pattern>*.sh)
# Exit:  0 all passed | 1 a case failed
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pattern="${1:-}"
pass=0
fails=()

for case_file in "$ROOT"/tests/cases/*"${pattern}"*.sh; do
  [[ -e "$case_file" ]] || continue
  [[ "$(basename "$case_file")" == _* ]] && continue   # helpers, not cases
  name="$(basename "$case_file" .sh)"
  work="$(mktemp -d)"
  mkdir -p "$work/home" "$work/state"
  log="$work/log"
  if env -i PATH="$ROOT/tests/mocks:/usr/local/bin:/usr/bin:/bin" HOME="$work/home" \
    MOCK_STATE="$work/state" LAB_ROOT_DIR="$ROOT" K8S_BREAK_FIX_LAB=1 \
    INJECT_TIMEOUT=3 VERIFY_TIMEOUT=1 RESET_TIMEOUT=3 \
    bash "$case_file" >"$log" 2>&1; then
    printf 'PASS  %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'FAIL  %s\n' "$name"
    sed 's/^/      | /' "$log" | tail -25
    fails+=("$name")
  fi
  rm -rf "$work"
done

printf '\n%d passed, %d failed\n' "$pass" "${#fails[@]}"
# Zero cases run is a failure, never a green result (a typo in the pattern or
# broken discovery must not pass in CI).
if ((pass + ${#fails[@]} == 0)); then
  printf 'ERROR: no test case matched%s.\n' "${pattern:+ \"$pattern\"}" >&2
  exit 1
fi
((${#fails[@]} == 0))
