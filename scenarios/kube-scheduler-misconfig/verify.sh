#!/usr/bin/env bash
# Checks whether the kube-scheduler-misconfig scenario has been fixed.
# All of these are required:
#   1. web has at least two replicas, all up to date and ready,
#   2. the kube-scheduler pod is Running and Ready, for VERIFY_STABLE seconds,
#   3. a NEW pod gets a node. Without this, placing the Pending pod by hand
#      (nodeName) or scaling web down would look like a fix.
# Usage: ./verify.sh [--once] [node]   (default: this machine's hostname)
#   --once  observe once and answer now, no waiting, no stability window (the
#           test pod still gets up to 20 s, only if 1 and 2 hold).
#           Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120)
#        VERIFY_STABLE=<seconds>   how long it must stay healthy (default 10)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="kube-scheduler-misconfig"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-$(hostname)}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
STABLE="${VERIFY_STABLE:-10}"
NS="break-fix-app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-scheduler.sh
source "${SCRIPT_DIR}/lib-scheduler.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$STABLE" =~ ^[0-9]+$ ]] || die "VERIFY_STABLE must be a whole number of seconds."

require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock
# This run's test pod is removed whatever happens; if that fails, its id stays
# recorded and the next check deletes it.
trap 'delete_recorded_probes || true' EXIT

# The namespace must be the one inject.sh created, by its recorded UID: one with
# the same name and label proves nothing. With any doubt lib.sh exits 2.
require_own_namespace() {
  read_scenario_namespace "$NS" "$SCENARIO"
  [[ "$NS_STATE" == ours ]] || {
    printf 'ERROR: the namespace %s of this scenario was not found. Run ./inject.sh first.\n' "$NS" >&2
    exit 2
  }
}
require_own_namespace

# Returns 0 two or more replicas, all ready | 1 not | 2 could not read.
web_ready() {
  local o want updated ready gen seen
  o="$(kubectl -n "$NS" get deployment web \
    -o jsonpath='{.spec.replicas}/{.status.updatedReplicas}/{.status.readyReplicas}/{.metadata.generation}/{.status.observedGeneration}' 2>/dev/null)" || return 2
  IFS=/ read -r want updated ready gen seen <<<"$o"
  [[ "$want" =~ ^[0-9]+$ ]] && ((want >= 2)) && [[ "$updated" == "$want" && "$ready" == "$want" && "$gen" == "$seen" ]]
}
not_ready() {
  printf 'NOT FIXED: web does not have its two replicas ready.\n'
  exit 1
}
cannot_look() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 2
}

deadline=$((SECONDS + TIMEOUT))
((ONCE == 0)) || deadline=$SECONDS STABLE=0
while true; do
  rc=0
  web_ready || rc=$?
  ((rc != 2)) || cannot_look "cannot read the web Deployment. If it is missing, run ./reset.sh, then ./inject.sh."
  if ((rc == 0)); then
    left=$((deadline - SECONDS))
    ((left > 0)) || left=0
    wait_for_scheduler "$left" "$STABLE" || rc=$?
    ((rc != 2)) || cannot_look "could not read the scheduler, or create, read or delete the test pod."
    if ((rc == 0)); then
      # All that took a while: is it still our namespace, and web still complete?
      # If not, look again until the same deadline.
      require_own_namespace
      web_ready || rc=$?
      ((rc != 2)) || cannot_look "cannot read the web Deployment."
      if ((rc != 0)); then
        ((SECONDS < deadline)) || not_ready
        sleep 3
        continue
      fi
      printf 'RECOVERED: every web pod is ready, and a new pod gets a node.\n'
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
    printf 'NOT FIXED: every web pod is ready, but a new pod would stay Pending.\n'
    exit 1
  fi
  ((SECONDS < deadline)) || not_ready
  sleep 3
done
