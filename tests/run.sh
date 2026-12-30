#!/usr/bin/env bash
# Regression tests for the lab scripts. No cluster needed: kubectl is faked by
# tests/mocks/kubectl. Each case runs with its own HOME and mock state.
#
# Cases run in parallel (most of their time is waiting); results are printed in
# order, and a case that leaves no result counts as failed.
#
# Usage: tests/run.sh [pattern]     (runs tests/cases/*<pattern>*.sh)
# Env:   TEST_JOBS=<n>  cases at the same time (default 4)
# Exit:  0 all passed | 1 a case failed
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pattern="${1:-}"
jobs_max="${TEST_JOBS:-4}"
[[ "$jobs_max" =~ ^[1-9][0-9]*$ ]] || {
  printf 'ERROR: TEST_JOBS must be a positive whole number.\n' >&2
  exit 1
}
pass=0
fails=()
names=()
results="$(mktemp -d)"
trap 'rm -rf "$results"' EXIT

# Fail closed: nothing runs unless every command that could reach a real machine
# is the fake one.
for tool in kubectl ssh sudo hostname multipass iptables ip; do
  [[ -x "$ROOT/tests/mocks/$tool" ]] || {
    printf 'ERROR: tests/mocks/%s is missing or not executable; nothing was run.\n' "$tool" >&2
    exit 1
  }
done

# Runs one case and writes <name>.log, then <name>.rc (its exit code).
run_case() { # <case file> <name>
  local work rc=0
  work="$(mktemp -d)"
  mkdir -p "$work/home" "$work/state"
  env -i PATH="$ROOT/tests/mocks:/usr/local/bin:/usr/bin:/bin" HOME="$work/home" \
    MOCK_STATE="$work/state" LAB_ROOT_DIR="$ROOT" K8S_BREAK_FIX_LAB=1 \
    INJECT_TIMEOUT=3 VERIFY_TIMEOUT=1 RESET_TIMEOUT=3 \
    bash "$1" >"$results/$2.log" 2>&1 </dev/null || rc=$?
  rm -rf "$work"
  printf '%s\n' "$rc" >"$results/$2.rc"
}

for case_file in "$ROOT"/tests/cases/*"${pattern}"*.sh; do
  [[ -e "$case_file" ]] || continue
  [[ "$(basename "$case_file")" == _* ]] && continue   # helpers, not cases
  name="$(basename "$case_file" .sh)"
  names+=("$name")
  while (($(jobs -rp | wc -l) >= jobs_max)); do wait -n || true; done
  run_case "$case_file" "$name" &
done
wait

for name in "${names[@]}"; do
  if [[ "$(cat "$results/$name.rc" 2>/dev/null)" == 0 ]]; then
    printf 'PASS  %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'FAIL  %s\n' "$name"
    sed 's/^/      | /' "$results/$name.log" 2>/dev/null | tail -25 || true
    fails+=("$name")
  fi
done

printf '\n%d passed, %d failed\n' "$pass" "${#fails[@]}"
# Zero cases run is a failure, never a green result (a typo in the pattern or
# broken discovery must not pass in CI).
if ((pass + ${#fails[@]} == 0)); then
  printf 'ERROR: no test case matched%s.\n' "${pattern:+ \"$pattern\"}" >&2
  exit 1
fi
((${#fails[@]} == 0))
