#!/usr/bin/env bash
# Checks whether the kube-proxy-broken scenario has been fixed.
# Three conditions, all required, twice in a row:
#   1. from client (on [node]), http://web returns the nginx page,
#   2. kube-proxy runs and is Ready on [node],
#   3. the kube-proxy DaemonSet schedules a pod on every node and all of them
#      are updated and ready, so the fix also holds for future Services and
#      every node.
# Usage: ./verify.sh [--once] [node]   (default node: node01)
#   --once  observe once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="kube-proxy-broken"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-node01}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
INTERVAL=5
NS="break-fix-app"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-kube-proxy.sh
source "${DIR}/lib-kube-proxy.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

require_lab_context

owner="$(kubectl get namespace "$NS" -o jsonpath='{.metadata.labels.k8s-break-fix-lab/scenario}' 2>/dev/null || true)"
if [[ "$owner" != "$SCENARIO" ]]; then
  printf 'ERROR: the namespace %s of this scenario was not found. Run ./inject.sh first.\n' "$NS" >&2
  exit 2
fi

passes=0
need=2
deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  need=1
  deadline=$SECONDS
fi
while true; do
  reach=fail
  # Not "| grep -q": with pipefail, grep exiting early can fail the pipeline.
  grep -q 'Welcome to nginx' <<<"$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://web/" 2>/dev/null || true)" && reach=ok

  # An API error is exit 2, never "no kube-proxy" (which would read as not fixed).
  if ! here="$(kube_proxy_ready_on "$NODE" 2>&1)" ||
    ! ds="$(kubectl -n kube-system get daemonset kube-proxy \
      -o jsonpath='{.status.desiredNumberScheduled}/{.status.numberReady}/{.status.updatedNumberScheduled}' 2>&1)" ||
    ! nodes="$(kubectl get nodes -o name 2>&1)"; then
    printf 'ERROR: cannot read kube-proxy or the nodes.\n' >&2
    exit 2
  fi
  IFS=/ read -r desired ds_ready updated <<<"$ds"
  total="$(grep -c . <<<"$nodes" || true)"
  everywhere=no
  [[ -n "$desired" && "$desired" == "$total" && "${ds_ready:-0}" == "$total" && "${updated:-0}" == "$total" ]] && everywhere=yes

  if [[ "$reach" == ok && "$here" == True && "$everywhere" == yes ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      printf 'RECOVERED: client reaches http://web, and kube-proxy is ready on %s and on all %s nodes.\n' "$NODE" "$total"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    passes=0
  fi

  # Out of time, but only if the last check FAILED: a passing check always
  # gets to finish the stability run.
  if ((SECONDS >= deadline && passes == 0)); then
    printf 'NOT FIXED: client %s http://web; kube-proxy on %s: %s; kube-proxy DaemonSet: %s of %s nodes scheduled, %s ready.\n' \
      "$([[ "$reach" == ok ]] && echo reaches || echo "cannot reach")" "$NODE" "${here:-no pod}" \
      "${desired:-?}" "$total" "${ds_ready:-0}"
    exit 1
  fi
  sleep "$INTERVAL"
done
