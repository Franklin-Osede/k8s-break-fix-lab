#!/usr/bin/env bash
# Restores the healthy state for the kube-proxy-broken scenario. Safe to run
# repeatedly.
#   1. kube-proxy DaemonSet: removes its affinity ONLY if it is exactly the one
#      inject.sh adds for [node], the DaemonSet carries the ownership mark added
#      with it AND its spec has not changed since; any other affinity is left
#      untouched.
#   2. Namespace break-fix-app, if this scenario created it: if its workload is
#      incomplete (interrupted inject), delete it; otherwise run verify.sh and
#      delete the namespace only if that passed.
#   3. Without the namespace, wait until kube-proxy is back on [node].
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error), or 0/1 for
# the kube-proxy check when there is no workload to verify.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="kube-proxy-broken"
NODE="${1:-}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-kube-proxy.sh
source "${DIR}/lib-kube-proxy.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"

# 1. The DaemonSet. A failed read is an error, never "no affinity". The
# affinity is removed only if the DaemonSet carries the mark this lab recorded,
# its spec has not changed since inject.sh patched it, AND the affinity is
# exactly the injected one; the patch tests all three, so a concurrent change
# makes the API reject it instead of being overwritten.
read_daemonset || die "Cannot read the kube-proxy DaemonSet (is the API server reachable?); state not changed."
mark="$(recorded_mark)" || mark=""
remove_hint() { # <JSON Pointer> <what>
  log "If $2 is not somebody else's, remove it yourself and run reset again: kubectl -n kube-system patch daemonset kube-proxy --type json -p '[{\"op\":\"remove\",\"path\":\"$1\"}]'"
}
if [[ -z "$DS_AFF" && -z "$DS_OWNER" ]]; then
  log "The kube-proxy DaemonSet has no affinity; nothing to undo there."
  rm -f "$MARK_FILE"
elif [[ -n "$DS_AFF" ]] && ! same_json "$DS_AFF" "$(injected_affinity "$NODE")"; then
  log "WARNING: the kube-proxy DaemonSet has an affinity that is not the injected one (${DS_AFF}); left untouched. The next injection needs a DaemonSet without one."
  remove_hint /spec/template/spec/affinity "the affinity"
elif [[ -z "$DS_OWNER" ]]; then
  log "WARNING: the kube-proxy DaemonSet has the same affinity inject.sh adds, but not this lab's ownership mark (${OWNER_KEY}); left untouched."
elif [[ -z "$mark" || "$DS_OWNER" != "$mark" ]]; then
  log "WARNING: the kube-proxy DaemonSet has a mark (${OWNER_KEY}) that is not the one this lab recorded (${MARK_FILE}); mark and affinity left untouched."
  [[ -z "$DS_AFF" ]] || remove_hint /spec/template/spec/affinity "the affinity"
  remove_hint "$OWNER_PATH" "the mark"
elif [[ -z "$DS_AFF" ]]; then
  kubectl -n kube-system patch daemonset kube-proxy --type json -p "$(remove_owner_patch "$mark")" >/dev/null ||
    die "Could not remove the ownership mark (did the DaemonSet change since it was read?); left untouched."
  rm -f "$MARK_FILE"
  log "The kube-proxy DaemonSet has no affinity; this lab's ownership mark removed."
elif [[ "$(owner_generation "$mark")" != "$DS_GEN" ]]; then
  log "WARNING: the kube-proxy DaemonSet's spec changed after the injection (generation ${DS_GEN}, mark ${mark}), so the affinity may be somebody else's; left untouched."
  remove_hint /spec/template/spec/affinity "the affinity"
else
  patch="$(remove_affinity_patch "$NODE" "$mark")" || die "Malformed ownership mark; left untouched."
  kubectl -n kube-system patch daemonset kube-proxy --type json -p "$patch" >/dev/null ||
    die "Could not remove the injected affinity (did the DaemonSet change since it was read?); left untouched."
  rm -f "$MARK_FILE"
  log "Injected affinity removed from the kube-proxy DaemonSet."
fi

# 2. The namespace. verify.sh does not mark the state: it is marked at the end,
# only once the cleanup has finished too.
read_scenario_namespace "$NS" "$SCENARIO"
if [[ "$NS_STATE" == ours ]] && ! delete_incomplete_workload "$NS" "$NS_UID" "$TIMEOUT"; then
  log "Checking the app:"
  rc=0
  verify_without_marking "${DIR}/verify.sh" "$NODE" || rc=$?
  if ((rc != 0)); then
    log "Verification failed; namespace ${NS} kept so the next reset can check again."
    exit "$rc"
  fi
  delete_scenario_namespace "$NS" "$NS_UID" "$TIMEOUT"
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# 3. No workload to verify: kube-proxy must be back on NODE. A failed read is
# retried; if the last one failed too, that is an error, not "not healthy".
deadline=$((SECONDS + TIMEOUT))
while true; do
  look=0
  ready="$(kube_proxy_ready_on "$NODE" 2>/dev/null)" || look=$?
  if ((look == 0)) && [[ "$ready" == True ]]; then break; fi
  if ((SECONDS >= deadline)); then
    ((look == 0)) || die "Cannot read the kube-proxy pods (is the API server reachable?); state not changed."
    log "kube-proxy is not running and Ready on ${NODE} after ${TIMEOUT}s."
    exit 1
  fi
  sleep 3
done
log "kube-proxy is running and Ready on ${NODE}."
state_mark_recovered "$SCENARIO" "$NODE"
exit 0
