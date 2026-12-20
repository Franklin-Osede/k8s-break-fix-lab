#!/usr/bin/env bash
# Restores the healthy state for the service-no-endpoints scenario.
# Safe to run repeatedly. If the namespace belongs to this scenario: puts the
# Service selector back ONLY if it is still exactly the injected value, runs
# verify.sh, then (only if it passed) deletes the namespace and waits for that. If the namespace is
# not there, there is nothing to undo.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error), or 0 when
# there was nothing to restore.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default node: node01)
set -euo pipefail

SCENARIO="service-no-endpoints"
NODE="${1:-node01}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
BROKEN_SELECTOR='{"app":"webapp"}'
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

# Undo the break only if the selector is still exactly what inject.sh set.
current="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.selector}' 2>/dev/null || true)"
if [[ "$current" == "$BROKEN_SELECTOR" ]]; then
  kubectl -n "$NS" patch service web --type merge -p '{"spec":{"selector":{"app":"web"}}}' >/dev/null ||
    die "Could not restore the web Service selector."
  log "Service selector restored to app=web."
else
  log "Service selector is not the injected one (${current:-missing}); left untouched."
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
kubectl delete namespace "$NS" --wait=false >/dev/null
kubectl wait --for=delete "namespace/${NS}" --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  die "Namespace ${NS} was not deleted within ${TIMEOUT}s."
log "Namespace ${NS} deleted."

exit "$rc"
