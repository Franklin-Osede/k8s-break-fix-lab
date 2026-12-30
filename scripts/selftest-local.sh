#!/usr/bin/env bash
# Runs scenario self-tests from the Mac, one at a time, and stops at the first
# failure, so a broken cluster never produces misleading results for the next
# scenario. Run it ON THE MAC, from anywhere inside the repo (macOS bash 3.2).
#
#   1. scripts/sync.sh (skip with --no-sync); stop if it fails.
#   2. For each scenario: run scripts/selftest.sh in the VM, showing its output.
#   3. Fetch the report of THAT run: the exact path the run printed on its
#      "Report:" line, never "the newest run". Check that it belongs to this
#      scenario and run, then write the local copy atomically
#      (REPORT_DIR/report-<scenario>.md). A failed run's report is kept too.
#   4. Stop at the first scenario that does not pass.
#
# Usage: scripts/selftest-local.sh [--no-sync] <scenario> [scenario...]
# Env:   VM          (default controlplane)
#        LAB_DIR     path of the lab in the VM, the same one sync.sh uses
#                    (default /home/ubuntu/k8s-break-fix-lab)
#        LAB_VMS     VMs whose clock must match this machine's
#                    (default "controlplane node01 node02")
#        MAX_SKEW    largest difference allowed, in seconds (default 5)
#        REPORT_DIR  (default ~/dev/personal/lab-reports)
# Exit:  0 all passed | 1 a scenario did not pass | 2 could not run
set -euo pipefail

VM="${VM:-controlplane}"
export LAB_DIR="${LAB_DIR:-/home/ubuntu/k8s-break-fix-lab}"
LAB_VMS="${LAB_VMS:-controlplane node01 node02}"
MAX_SKEW="${MAX_SKEW:-5}"
REPORT_DIR="${REPORT_DIR:-$HOME/dev/personal/lab-reports}"

die() {
  printf '[selftest-local] ERROR: %s\n' "$*" >&2
  exit 2
}
log() { printf '[selftest-local] %s\n' "$*" >&2; }

do_sync=1
if [[ "${1:-}" == "--no-sync" ]]; then
  do_sync=0
  shift
fi
(($# > 0)) || die "Usage: scripts/selftest-local.sh [--no-sync] <scenario> [scenario...]"
for s in "$@"; do
  [[ "$s" =~ ^[a-z0-9-]+$ ]] || die "Invalid scenario name: '${s}'."
done

command -v multipass >/dev/null 2>&1 || die "multipass not found. Run this on the Mac, not inside a VM."
cd "$(git rev-parse --show-toplevel 2>/dev/null)" || die "Not inside the k8s-break-fix-lab git repository."
for s in "$@"; do
  [[ -d "scenarios/$s" ]] || die "Scenario not found: '${s}'."
done
[[ "$LAB_DIR" =~ ^/[A-Za-z0-9._/-]+$ ]] || die "LAB_DIR must be an absolute path without spaces or quotes."
[[ "$MAX_SKEW" =~ ^[0-9]+$ ]] || die "MAX_SKEW must be a whole number of seconds."
mkdir -p "$REPORT_DIR"

# The VMs' clocks can fall behind (seen on 2026-12-27: 76 minutes, not corrected
# by NTP). Several labs read journals and events by time, and a run ID carries
# the VM's time, so stop before testing anything.
for vm in $LAB_VMS; do
  vm_time="$(multipass exec "$vm" -- date +%s </dev/null)" && [[ "$vm_time" =~ ^[0-9]+$ ]] ||
    die "Cannot read the clock of ${vm}; nothing was tested."
  skew=$(($(date +%s) - vm_time))
  ((${skew#-} <= MAX_SKEW)) ||
    die "The clock of ${vm} is ${skew}s behind this machine's (more than ${MAX_SKEW}s); nothing was tested. Set all of them: for n in ${LAB_VMS}; do multipass exec \$n -- sudo date -u -s \"@\$(date +%s)\"; done"
done

if ((do_sync == 1)); then
  scripts/sync.sh "$VM" || die "Sync failed; nothing was tested."
fi

passed=0
for s in "$@"; do
  printf '\n'
  out="$(mktemp)"
  rc=0
  # pipefail: rc is the self-test's exit code, not tee's.
  multipass exec "$VM" -- bash -c "cd '${LAB_DIR}' && K8S_BREAK_FIX_LAB=1 scripts/selftest.sh ${s}" 2>&1 |
    tee "$out" || rc=$?

  report="$(sed -n 's/^Report: //p' "$out" | tail -n 1)"
  rm -f "$out"
  local_copy="${REPORT_DIR}/report-${s}.md"
  if [[ -n "$report" ]]; then
    run_id="$(basename "$(dirname "$report")")"
    tmp="${REPORT_DIR}/.report-${s}.md.tmp"
    if multipass exec "$VM" -- cat "$report" >"$tmp" 2>/dev/null &&
      grep -qx "# Self-test report: ${s}" "$tmp" &&
      grep -qx -- "- Run: ${run_id}" "$tmp"; then
      mv -f "$tmp" "$local_copy"
      log "Report of run ${run_id} saved to ${local_copy}."
    else
      rm -f "$tmp"
      log "Could not fetch or validate the report ${report}; ${local_copy} was not changed."
      ((rc != 0)) || rc=2
    fi
  else
    log "This run produced no report (it stopped before testing); ${local_copy} was not changed."
    ((rc != 0)) || rc=2
  fi

  if ((rc != 0)); then
    log "Stopping: ${s} did not pass (exit ${rc}). Remaining scenarios were not run."
    log "Check the cluster before continuing (scripts/random.sh reveal, reset)."
    exit 1
  fi
  passed=$((passed + 1))
done

printf '\n'
log "All ${passed} scenario(s) passed: $*"
