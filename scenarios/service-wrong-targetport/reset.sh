#!/usr/bin/env bash
# Restores the healthy state for the service-wrong-targetport scenario.
# Safe to run repeatedly. If the namespace belongs to this scenario: puts the
# Service targetPort back ONLY if it is still exactly the injected value, runs
# verify.sh, then (only if it passed) deletes the namespace and waits for that. If the namespace is
# not there, there is nothing to undo.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error), or 0 when
# there was nothing to restore.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default node: node01)
set -euo pipefail

SCENARIO="service-wrong-targetport"
NODE="${1:-node01}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
BROKEN_PORT=8080
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context

# A failed lookup is an error, never "no namespace, nothing to restore".
ns_info="$(kubectl get namespace "$NS" --ignore-not-found -o jsonpath='{.metadata.name} {.metadata.labels.k8s-break-fix-lab/scenario}')" ||
  die "Cannot read namespace ${NS} (is the API server reachable?); state not changed."
owner="${ns_info#* }"
[[ -n "$ns_info" ]] || owner=""
if [[ "$owner" != "$SCENARIO" ]]; then
  if [[ -n "$ns_info" ]]; then
    log "Namespace ${NS} exists but was not created by ${SCENARIO} (label: '${owner:-none}'); left untouched."
  else
    log "Nothing to restore: namespace ${NS} does not exist."
  fi
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# An interrupted inject can leave the namespace without its whole workload.
if delete_incomplete_workload "$NS" "$TIMEOUT"; then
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

# verify.sh decides the exit code and marks the state as recovered.
log "Checking the Service:"
rc=0
"${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?

# If verification failed, keep the namespace: the next reset must be able to
# check again, instead of finding nothing and calling it recovered.
if ((rc != 0)); then
  log "Verification failed; namespace ${NS} kept so the next reset can check again."
  exit "$rc"
fi

# Remove the workload, so the next injection starts clean.
delete_scenario_namespace "$NS" "$TIMEOUT"

exit "$rc"
