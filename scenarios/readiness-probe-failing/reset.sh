#!/usr/bin/env bash
# Restores the healthy state for the readiness-probe-failing scenario.
# Safe to run repeatedly. If the namespace belongs to this scenario: puts the
# readiness probe path back ONLY if it is still exactly the injected value,
# runs verify.sh, then (only if it passed) deletes the namespace and waits for
# that. If the namespace is not there, there is nothing to undo.
# Env: K8S_BREAK_FIX_ABANDON=1  give up: delete the namespace even if the check
#      fails, and with it every change made inside it.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error), or 0 when
# there was nothing to restore.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="readiness-probe-failing"
NODE="${1:-}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
BROKEN_PATH=/healthz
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

# Undo the break only if the probe path is still exactly what inject.sh set. The
# patch tests it again, so a change made meanwhile is never overwritten.
# A failed lookup is an error, never "already fixed".
current="$(kubectl -n "$NS" get deployment web -o jsonpath='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}')" ||
  die "Cannot read the web Deployment (is the API server reachable?); state not changed."
if [[ "$current" == "$BROKEN_PATH" ]]; then
  kubectl -n "$NS" patch deployment web --type json \
    -p "[{\"op\":\"test\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"${BROKEN_PATH}\"},{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"/\"}]" >/dev/null ||
    die "Could not restore the readiness probe path (did it change since it was read?)."
  log "Readiness probe path restored to /."
else
  log "Readiness probe path is not the injected one (${current:-missing}); left untouched."
fi

# verify.sh decides the exit code. The state is marked as recovered below, only
# once the cleanup has finished too.
log "Checking the app:"
rc=0
verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?

# If verification failed, keep the namespace: the next reset must be able to
# check again, instead of finding nothing and calling it recovered.
keep_namespace_unless_abandoned "$NS" "$rc"

# Remove the workload, so the next injection starts clean.
delete_scenario_namespace "$NS" "$NS_UID" "$TIMEOUT"
state_mark_recovered "$SCENARIO" "$NODE"
exit 0
