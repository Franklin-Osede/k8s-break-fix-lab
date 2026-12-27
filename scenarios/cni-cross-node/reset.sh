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

# Remote exit codes: 0 rule(s) removed | 10 nothing recorded | 11 recorded, but already gone
#                    13 the firewall or the record could not be read: record kept.
# iptables -C exits 1 when there is no such rule. Any other error (e.g. 4, no
# permission or a locked table) means "could not look": the record must stay,
# or the rule could never be found again.
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
DIR=/var/lib/k8s-break-fix/cni-cross-node
COMMENT=node-hardening

rm -f "$DIR/port.tmp"
[[ -f "$DIR/port" ]] || exit 10
port="$(cat "$DIR/port")"
[[ "$port" =~ ^[0-9]+$ ]] || { echo "the record $DIR/port is not a port" >&2; exit 13; }

removed=0
# Only rules with the scenario's port AND comment: never a rule you added yourself.
while true; do
  c=0
  iptables -w 5 -C INPUT -p udp --dport "$port" -m comment --comment "$COMMENT" -j DROP 2>/dev/null || c=$?
  ((c != 1)) || break
  ((c == 0)) || { echo "iptables -C failed (exit $c)" >&2; exit 13; }
  iptables -w 5 -D INPUT -p udp --dport "$port" -m comment --comment "$COMMENT" -j DROP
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
  13) die "Could not read the firewall or the injection record on ${NODE}; nothing changed there and the record is kept. Fix that and run reset again." ;;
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
  delete_scenario_namespace "$NS" "$TIMEOUT"
elif [[ -n "$ns_info" ]]; then
  log "Namespace ${NS} exists but was not created by ${SCENARIO} (label: '${owner:-none}'); left untouched."
fi

# verify.sh reports the health, decides the exit code and marks the state as
# recovered on success.
log "Checking pod traffic between nodes:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
