#!/usr/bin/env bash
# Restores the healthy state for the cni-cross-node scenario.
# Safe to run repeatedly. It removes only the exact firewall rule that
# inject.sh added (recorded port + its comment), deletes the namespace only if
# this scenario created it (label check) and waits for that, then runs verify.sh.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error).
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default node: node01)
set -euo pipefail

NODE="${1:-node01}"
NS="break-fix-app"
SCENARIO="cni-cross-node"
TIMEOUT="${RESET_TIMEOUT:-120}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
require_worker_node "$NODE"

# Remote exit codes: 0 rule(s) removed | 10 nothing recorded | 11 recorded, but already gone.
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
DIR=/var/lib/k8s-break-fix/cni-cross-node
COMMENT=node-hardening

[[ -f "$DIR/port" ]] || exit 10
port="$(cat "$DIR/port")"
[[ "$port" =~ ^[0-9]+$ ]] || { rm -f "$DIR/port"; exit 10; }

removed=0
# Only rules with the scenario's port AND comment: never a rule you added yourself.
while iptables -C INPUT -p udp --dport "$port" -m comment --comment "$COMMENT" -j DROP 2>/dev/null; do
  iptables -D INPUT -p udp --dport "$port" -m comment --comment "$COMMENT" -j DROP
  removed=$((removed + 1))
done
# The injection is undone: remove the record so a second reset is a no-op.
rm -f "$DIR/port"
((removed > 0)) || exit 11
REMOTE

case "$rc" in
  0) log "Firewall rule from the injection removed on ${NODE}." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11) log "The rule from the injection was already gone on ${NODE} (fixed by hand)." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# Remove the workload, but only if THIS scenario created the namespace: it is
# shared with other scenarios. Wait for the deletion, so the next injection
# does not find it still Terminating.
# A failed lookup is an error: otherwise a transient API failure here would
# skip the deletion, verify.sh would pass on its own probe pods, and the
# scenario would be "recovered" with its namespace still there.
ns_info="$(kubectl get namespace "$NS" --ignore-not-found -o jsonpath='{.metadata.name} {.metadata.labels.k8s-break-fix-lab/scenario}')" ||
  die "Cannot read namespace ${NS} (is the API server reachable?); state not changed."
owner="${ns_info#* }"
[[ -n "$ns_info" ]] || owner=""
if [[ "$owner" == "$SCENARIO" ]]; then
  kubectl delete namespace "$NS" --wait=false >/dev/null
  kubectl wait --for=delete "namespace/${NS}" --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
    die "Namespace ${NS} was not deleted within ${TIMEOUT}s."
  log "Namespace ${NS} deleted."
elif [[ -n "$ns_info" ]]; then
  log "Namespace ${NS} exists but was not created by ${SCENARIO} (label: '${owner:-none}'); left untouched."
fi

# verify.sh reports the health, decides the exit code and marks the state as
# recovered on success.
log "Checking pod traffic between nodes:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
