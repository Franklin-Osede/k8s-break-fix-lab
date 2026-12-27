#!/usr/bin/env bash
# Helpers for scenarios/<name>/drill.sh. Sourced, not executed.
#
# A drill is the scripted version of the video: the same commands, in the same
# order, with stable step IDs (S = symptom, D = diagnosis, F = fix, C = clean).
# Every command and its real output go to the run transcript; assertions check
# the evidence, so a drill cannot "pass" just because commands ran.
#
# Interface of a drill:   drill.sh <symptom|diagnose|fix|clean> [node]
# Exit:                   0 all assertions passed | 1 an assertion failed | 2 error
# Needs RUN_DIR (set by scripts/selftest.sh).
# shellcheck disable=SC2016  # backticks in printf formats are Markdown

# shellcheck source=SCRIPTDIR/../lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib.sh"

[[ -n "${RUN_DIR:-}" && -d "${RUN_DIR}" ]] || die "RUN_DIR is not set; drills are run by scripts/selftest.sh."

TRANSCRIPT="${RUN_DIR}/transcript.md"
DRILL_VARS="${RUN_DIR}/drill.vars"
DRILL_FAILS=0
LAST_OUT=""
LAST_RC=0

# Starts a step. Usage: step D03 "Call the web pod by IP"
step() {
  printf '\n### %s: %s\n\n' "$1" "$2" >>"$TRANSCRIPT"
}

# Runs a command shown in the video and records it with its output.
# Usage: run [--on NODE] [--retry N] "command"
#   --on NODE   run it on that node (ssh from the control plane)
#   --retry N   try up to N times, 3s apart, until it exits 0
run() {
  local on="" retry=1 cmd attempt where
  while [[ "${1:-}" == --* ]]; do
    case "$1" in
      --on) on="$2"; shift 2 ;;
      --retry) retry="$2"; shift 2 ;;
      *) die "run: unknown option $1" ;;
    esac
  done
  cmd="$1"
  where="${on:-$(hostname -s)}"
  for ((attempt = 1; attempt <= retry; attempt++)); do
    LAST_RC=0
    if [[ -n "$on" ]]; then
      LAST_OUT="$(lab_on_node "$on" "$cmd" 2>&1)" || LAST_RC=$?
    else
      LAST_OUT="$(bash -c "$cmd" 2>&1)" || LAST_RC=$?
    fi
    ((LAST_RC == 0)) && break
    ((attempt < retry)) && sleep 3
  done
  {
    printf '`%s$ %s`\n\n' "$where" "$cmd"
    printf '```text\n%s\n```\n' "$LAST_OUT"
    printf 'exit: %s\n\n' "$LAST_RC"
  } >>"$TRANSCRIPT"
}

pass() { printf -- '- PASS: %s\n' "$1" >>"$TRANSCRIPT"; }
fail() {
  printf -- '- FAIL: %s\n' "$1" >>"$TRANSCRIPT"
  DRILL_FAILS=$((DRILL_FAILS + 1))
}

# Assertions on the last run.
expect_ok() { if ((LAST_RC == 0)); then pass "${1:-command succeeded}"; else fail "${1:-command succeeded} (exit ${LAST_RC})"; fi; }
expect_error() { if ((LAST_RC != 0)); then pass "${1:-command failed as expected}"; else fail "${1:-command failed as expected} (it succeeded)"; fi; }
expect_out() { if grep -Eq -- "$1" <<<"$LAST_OUT"; then pass "${2:-output matches /$1/}"; else fail "${2:-output matches /$1/}"; fi; }
expect_no_out() { if grep -Eq -- "$1" <<<"$LAST_OUT"; then fail "${2:-output does not match /$1/}"; else pass "${2:-output does not match /$1/}"; fi; }

# Rule for silent checks: "I could not look" must never pass as "nothing there".
# A negative check (gone, empty, zero, no rule) must first prove that the API or
# the node answered. Capture output with out_or_fail and return 1 if it fails:
#   o="$(out_or_fail kubectl get ns "$NS" --ignore-not-found -o name)" || return 1
#   [[ -z "$o" ]]
# out_or_fail prints the command's stdout and returns its exit code.
out_or_fail() {
  local o rc=0
  o="$("$@" 2>/dev/null)" || rc=$?
  printf '%s' "$o"
  return "$rc"
}

# Silent check, not shown in the video. Usage: check "description" command...
# The command runs in this shell (functions and variables available).
check() {
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

# Retries a silent check for up to N seconds. Usage: check_within 30 "desc" command...
check_within() {
  local secs="$1" desc="$2" deadline
  shift 2
  deadline=$((SECONDS + secs))
  until "$@" >/dev/null 2>&1; do
    if ((SECONDS >= deadline)); then fail "$desc (within ${secs}s)"; return 0; fi
    sleep 3
  done
  pass "$desc"
}

# For the fix phase: once the repair itself failed (e.g. its patch was rejected
# because somebody changed the object), stop. Restarting or waiting for things
# after that proves nothing and could act on somebody else's change.
fix_failed() { ((DRILL_FAILS > 0)); }

# Values shared between phases (each phase is a separate process).
save_var() {
  [[ "$1" =~ ^[A-Z_][A-Z0-9_]*$ ]] || die "save_var: bad name $1"
  [[ "$2" != *$'\n'* ]] || die "save_var: value for $1 has a newline"
  printf '%s=%s\n' "$1" "$2" >>"$DRILL_VARS"
}
load_vars() {
  [[ -f "$DRILL_VARS" ]] || return 0
  local k v
  while IFS='=' read -r k v; do
    [[ "$k" =~ ^[A-Z_][A-Z0-9_]*$ ]] && printf -v "$k" '%s' "$v"
  done <"$DRILL_VARS"
}

# Dispatches the phase and exits with the result. Call at the end of drill.sh.
drill_main() {
  local phase="${1:-}"
  case "$phase" in
    symptom | diagnose | fix | clean) ;;
    *) die "usage: drill.sh <symptom|diagnose|fix|clean> [node]" ;;
  esac
  declare -F "$phase" >/dev/null || die "drill.sh has no '${phase}' phase."
  load_vars
  "$phase"
  ((DRILL_FAILS == 0)) || exit 1
  exit 0
}
