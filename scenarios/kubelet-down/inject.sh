#!/usr/bin/env bash
# Breaks the target node for the kubelet-down scenario.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for NotReady (default 120)
set -euo pipefail

SCENARIO="kubelet-down"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
INTERVAL=5

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

# Safety first: opt-in switch, right cluster, nothing pending, worker only.
require_lab_switch
require_lab_context
require_no_active_injection
require_worker_node "$NODE"
require_node_ready "$NODE"

# Start from a known state: a node can still be reported Ready for a while
# after its kubelet stopped, so check the service itself too.
lab_ssh "$NODE" 'systemctl is-active --quiet kubelet' ||
  die "The kubelet is not active on ${NODE} (or ssh failed); refusing to inject."

# Record the attempt BEFORE touching the node, so an interrupted or failed
# injection (e.g. ssh drops) is still visible and recoverable.
state_write "$SCENARIO" "$NODE" injecting

# Stop (but do not disable) the kubelet on the node.
if ! lab_ssh "$NODE" 'sudo -n systemctl stop kubelet'; then
  state_write "$SCENARIO" "$NODE" failed
  die "Injection failed on ${NODE} (ssh or sudo error). Run ./reset.sh ${NODE} to restore."
fi

# Only mark the scenario active once the node is really no longer Ready
# (the control plane needs ~40s without kubelet heartbeats to notice).
log "${NODE} changed; waiting up to ${TIMEOUT}s for the node to become NotReady."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  sleep "$INTERVAL"
  # NotReady alone could have another cause: kubelet must (still) be stopped.
  # A failed read of either is no evidence.
  if node_not_ready_status "$NODE" >/dev/null && service_is_inactive "$NODE" kubelet; then
    state_write "$SCENARIO" "$NODE" active
    log "Injection complete. Check your fix with ./verify.sh, or give up with ./reset.sh."
    exit 0
  fi
done

state_write "$SCENARIO" "$NODE" failed
die "The kubelet was stopped on ${NODE}, but the break could not be confirmed within ${TIMEOUT}s (node NotReady and kubelet inactive). Run ./reset.sh ${NODE} to restore."
