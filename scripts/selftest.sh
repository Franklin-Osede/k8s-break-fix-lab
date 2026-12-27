#!/usr/bin/env bash
# Acceptance test for one scenario, run ON the control-plane node.
#
# Two paths, each from a healthy cluster back to a healthy cluster:
#   Recovery:    inject -> symptom -> verify --once (expect 1) -> diagnose ->
#                fix -> verify (expect 0) -> reset -> reset again
#   Abandonment: inject -> verify --once (expect 1) -> reset -> reset again
# Then a clean-environment check. If a stage fails, the rest of that path is
# skipped and an emergency reset runs. A failed clean check fails the run.
#
# Usage:  K8S_BREAK_FIX_LAB=1 scripts/selftest.sh <scenario> [node]
# Env:    LAB_REVISION  revision to record (default: .lab-revision from sync.sh, else a checksum)
# Output: ~/.k8s-break-fix/runs/<run-id>/report.md   (transcript.md, results.tsv)
#         ~/.k8s-break-fix/runs/<scenario>-latest -> that run (only once its report exists)
# Exit:   0 PASS | 1 FAIL | 2 could not start | 130 interrupted (report says FAIL)
#
# The scenario needs drill.sh and a verify.sh that supports --once.
# shellcheck disable=SC2016  # backticks in printf formats are Markdown, not expansions
set -euo pipefail

# shellcheck source=SCRIPTDIR/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

SCENARIO="${1:-}"
NODE="${2:-node01}"
[[ "$SCENARIO" =~ ^[a-z0-9-]+$ && -d "${LAB_ROOT}/scenarios/${SCENARIO}" ]] ||
  die "Usage: scripts/selftest.sh <scenario> [node]  (scenario not found: '${SCENARIO}')"
DIR="${LAB_ROOT}/scenarios/${SCENARIO}"

# runs/<scenario>-latest points at the report of the LAST COMPLETED run of this
# scenario. Remove it before any check: if this run stops for any reason
# before its report exists, reading the link fails instead of silently
# returning an older report. (scripts/selftest-local.sh does not rely on it:
# it reads the exact "Report:" path this run prints.)
LATEST="${STATE_DIR}/runs/${SCENARIO}-latest"
rm -f "$LATEST"

# Takes the lab lock for the whole run; child scripts see it and do not lock again.
require_lab_switch
require_lab_context
require_no_active_injection

[[ -x "${DIR}/drill.sh" ]] || die "${SCENARIO} has no executable drill.sh yet."
grep -q -- '--once' "${DIR}/verify.sh" || die "${SCENARIO}/verify.sh does not support --once yet."

# Control-plane scenarios get no node argument (same rule as random.sh).
# They run on this machine (their default is its hostname), so that is the node
# the report must name.
TARGET=("$NODE")
REPORT_NODE="$NODE"
if [[ "$(cat "${DIR}/target" 2>/dev/null || true)" == "control-plane" ]]; then
  TARGET=()
  REPORT_NODE="$(hostname)"
fi

RUN_ID="${SCENARIO}-$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="${STATE_DIR}/runs/${RUN_ID}"
export RUN_DIR
(umask 077 && mkdir -p "$RUN_DIR")
TRANSCRIPT="${RUN_DIR}/transcript.md"
RESULTS="${RUN_DIR}/results.tsv"
REPORT="${RUN_DIR}/report.md"
: >"$TRANSCRIPT"
: >"$RESULTS"

# Revision: LAB_REVISION, else what scripts/sync.sh recorded, else a checksum.
REVISION="${LAB_REVISION:-}"
if [[ -z "$REVISION" && -f "${LAB_ROOT}/.lab-revision" ]]; then
  REVISION="$(sed -n 's/^branch=//p' "${LAB_ROOT}/.lab-revision") @ $(sed -n 's/^revision=//p' "${LAB_ROOT}/.lab-revision")"
fi
if [[ -z "$REVISION" ]]; then
  REVISION="files-sha256:$(cd "$LAB_ROOT" && find "scenarios/${SCENARIO}" scripts -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)"
fi

result() { printf '%s\t%s\t%s\n' "$1" "$2" "${3:-}" >>"$RESULTS"; }

# Runs one stage and records it. Usage: stage "Name" <expected exit> command...
stage() {
  local name="$1" want="$2" rc=0 out start
  shift 2
  start=$SECONDS
  printf '\n## %s\n\n`%s`\n\n' "$name" "${*#"${LAB_ROOT}/"}" >>"$TRANSCRIPT"
  out="$("$@" 2>&1)" || rc=$?
  {
    # Drills write their own steps to the transcript and print nothing, so
    # only show a block when the command printed something.
    [[ -n "$out" ]] && printf '```text\n%s\n```\n' "$out"
    printf 'exit: %s (expected %s), %ss\n' "$rc" "$want" "$((SECONDS - start))"
  } >>"$TRANSCRIPT"
  if [[ "$rc" == "$want" ]]; then
    result "$name" PASS "$((SECONDS - start))s"
    printf '  %-28s PASS\n' "$name"
    return 0
  fi
  result "$name" FAIL "exit ${rc}, expected ${want}"
  printf '  %-28s FAIL (exit %s, expected %s)\n' "$name" "$rc" "$want"
  return 1
}

skip() {
  local s
  for s in "$@"; do
    result "$s" SKIPPED ""
    printf '  %-28s SKIPPED\n' "$s"
  done
}

# Every inject.sh records its attempt in the state file BEFORE it changes
# anything. If the state file is unchanged since just before the last inject,
# that inject refused in its pre-checks and changed nothing: a reset then
# could only touch what this lab did not create (start a kubelet someone
# stopped, remove an affinity someone set), so it is skipped.
state_snapshot() { cat "$STATE_FILE" 2>/dev/null || true; }
BEFORE_INJECT="$(state_snapshot)"
emergency_reset() {
  if [[ "$(state_snapshot)" == "$BEFORE_INJECT" ]]; then
    result "Emergency reset" SKIPPED "inject changed nothing"
    printf '  %-28s SKIPPED (inject refused before changing anything)\n' "Emergency reset"
    printf '\n## Emergency reset\n\nSkipped: the state file is unchanged since before inject.sh ran, so inject.sh refused in its pre-checks and changed nothing; nothing to reset.\n' >>"$TRANSCRIPT"
    return 0
  fi
  stage "Emergency reset" 0 "${DIR}/reset.sh" "${TARGET[@]}" || true
}

# --- Report ------------------------------------------------------------------
write_report() {
  local overall=PASS node_info tmp
  grep -qE $'\t(FAIL|SKIPPED)\t' "$RESULTS" && overall=FAIL
  node_info="$(kubectl get node "$REPORT_NODE" -o jsonpath='{.status.nodeInfo.kubeletVersion} / {.status.nodeInfo.containerRuntimeVersion} / {.status.nodeInfo.osImage}' 2>/dev/null || echo unknown)"
  # Written to a temporary file and renamed, so a half-written report can
  # never exist under the real name.
  tmp="${REPORT}.tmp"
  {
    printf '# Self-test report: %s\n\n' "$SCENARIO"
    printf -- '- Result: **%s**\n' "$overall"
    printf -- '- Scenario: %s\n' "$SCENARIO"
    printf -- '- Run: %s\n' "$RUN_ID"
    printf -- '- Revision: %s\n' "$REVISION"
    printf -- '- Target node: %s\n' "$REPORT_NODE"
    printf -- '- Node: %s\n\n' "$node_info"
    printf '| Stage | Result | Detail |\n| --- | --- | --- |\n'
    while IFS=$'\t' read -r n r d; do printf '| %s | %s | %s |\n' "$n" "$r" "$d"; done <"$RESULTS"
    printf '\n---\n\n# Transcript\n'
    cat "$TRANSCRIPT"
  } >"$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$REPORT"
  ln -sfn "$RUN_DIR" "$LATEST"
  OVERALL="$overall"
}

# Ctrl+C or a kill: record it, run an emergency reset, write a report that can
# never say PASS, and stop. (A VM crash or kill -9 cannot be caught; the
# persistent state file and each scenario's records cover that case.)
on_interrupt() {
  trap - INT TERM
  printf '\n  %-28s INTERRUPTED, running emergency reset\n' "Self-test"
  result "Interrupted" FAIL "signal received"
  printf '\n## Interrupted\n\nSignal received; emergency reset follows.\n' >>"$TRANSCRIPT"
  emergency_reset
  write_report
  printf '\n  %-28s %s\n\nReport: %s\n' "OVERALL" "$OVERALL" "$REPORT"
  exit 130
}
trap on_interrupt INT TERM

printf 'Self-test %s (node %s)\n' "$SCENARIO" "$REPORT_NODE"

# --- Recovery path -----------------------------------------------------------
recovery_ok=1
if stage "Injection" 0 "${DIR}/inject.sh" "${TARGET[@]}"; then
  if stage "Opening symptom" 0 "${DIR}/drill.sh" symptom "$NODE" &&
    stage "Broken verification" 1 "${DIR}/verify.sh" --once "${TARGET[@]}" &&
    stage "Diagnostic evidence" 0 "${DIR}/drill.sh" diagnose "$NODE" &&
    stage "Automated repair" 0 "${DIR}/drill.sh" fix "$NODE" &&
    stage "Recovery verification" 0 "${DIR}/verify.sh" "${TARGET[@]}"; then
    stage "Reset after repair" 0 "${DIR}/reset.sh" "${TARGET[@]}" || recovery_ok=0
    stage "Reset idempotency" 0 "${DIR}/reset.sh" "${TARGET[@]}" || recovery_ok=0
  else
    recovery_ok=0
    emergency_reset
  fi
else
  recovery_ok=0
  emergency_reset
fi
if ((recovery_ok == 0)); then
  # Fill in the stages that did not run, so the table is always complete.
  for s in "Opening symptom" "Broken verification" "Diagnostic evidence" "Automated repair" \
    "Recovery verification" "Reset after repair" "Reset idempotency"; do
    grep -q "^${s}"$'\t' "$RESULTS" || skip "$s"
  done
fi

# --- Abandonment path (only after a clean recovery path) ---------------------
if ((recovery_ok == 1)); then
  BEFORE_INJECT="$(state_snapshot)"
  if stage "Re-injection" 0 "${DIR}/inject.sh" "${TARGET[@]}" &&
    stage "Broken again" 1 "${DIR}/verify.sh" --once "${TARGET[@]}"; then
    stage "Reset while broken" 0 "${DIR}/reset.sh" "${TARGET[@]}" || true
    stage "Reset idempotency (2)" 0 "${DIR}/reset.sh" "${TARGET[@]}" || true
  else
    emergency_reset
    skip "Reset while broken" "Reset idempotency (2)"
  fi
else
  skip "Re-injection" "Broken again" "Reset while broken" "Reset idempotency (2)"
fi

# --- Clean environment -------------------------------------------------------
status="$(state_get status)"
if [[ "$status" == "recovered" ]]; then
  result "State recovered" PASS ""
  printf '  %-28s PASS\n' "State recovered"
else
  result "State recovered" FAIL "status=${status:-none}"
  printf '  %-28s FAIL (status=%s)\n' "State recovered" "${status:-none}"
fi
stage "Environment clean" 0 "${DIR}/drill.sh" clean "$NODE" || true

write_report
printf '  %s\n  %-28s %s\n\nReport: %s\n' "----------------------------------------" "OVERALL" "$OVERALL" "$REPORT"
[[ "$OVERALL" == PASS ]]
