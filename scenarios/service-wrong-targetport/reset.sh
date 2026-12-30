#!/usr/bin/env bash
# Restores the healthy state for the service-wrong-targetport scenario.
# Safe to run repeatedly. If the namespace belongs to this scenario: puts the
# Service targetPort back ONLY if it is still exactly the injected value, runs
# verify.sh, then (only if it passed) deletes the namespace and waits for that. If the namespace is
# not there, there is nothing to undo.
# Env: K8S_BREAK_FIX_ABANDON=1  give up: delete the namespace even if the check
#      fails, and with it every change made inside it.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error), or 0 when
# there was nothing to restore.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="service-wrong-targetport"
NODE="${1:-}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
BROKEN_PORT=8080
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"

read_scenario_namespace "$NS" "$SCENARIO"
if [[ "$NS_STATE" != ours ]]; then
  [[ "$NS_STATE" == foreign ]] || log "Nothing to restore: namespace ${NS} does not exist."
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# An interrupted inject can leave the namespace without its whole workload.
if delete_incomplete_workload "$NS" "$NS_UID" "$TIMEOUT"; then
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# Undo the break only if the targetPort is still exactly what inject.sh set. The
# patch tests it again, so a change made meanwhile is never overwritten.
# A failed lookup is an error, never "already fixed".
current="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.ports[0].targetPort}')" ||
  die "Cannot read the web Service (is the API server reachable?); state not changed."
if [[ "$current" == "$BROKEN_PORT" ]]; then
  kubectl -n "$NS" patch service web --type json \
    -p "[{\"op\":\"test\",\"path\":\"/spec/ports/0/targetPort\",\"value\":${BROKEN_PORT}},{\"op\":\"replace\",\"path\":\"/spec/ports/0/targetPort\",\"value\":80}]" >/dev/null ||
    die "Could not restore the web Service targetPort (did it change since it was read?)."
  log "Service targetPort restored to 80."
else
  log "Service targetPort is not the injected one (${current:-missing}); left untouched."
fi

# verify.sh decides the exit code. The state is marked as recovered below, only
# once the cleanup has finished too.
log "Checking the Service:"
rc=0
verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?

# If verification failed, keep the namespace: the next reset must be able to
# check again, instead of finding nothing and calling it recovered.
keep_namespace_unless_abandoned "$NS" "$rc"

# Remove the workload, so the next injection starts clean.
delete_scenario_namespace "$NS" "$NS_UID" "$TIMEOUT"
state_mark_recovered "$SCENARIO" "$NODE"
exit 0
