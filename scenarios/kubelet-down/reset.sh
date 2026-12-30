#!/usr/bin/env bash
# Restores the healthy state for the kubelet-down scenario.
# Safe to run repeatedly. Uses `systemctl start` only: it never enables a
# service, so a kubelet that was disabled before the scenario stays disabled.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="kubelet-down"
NODE="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"
require_worker_node "$NODE"

# Start the kubelet only if this scenario's injection is still pending on this node:
# a kubelet somebody else stopped is not ours to start.
if state_is_pending "$SCENARIO" "$NODE"; then
  lab_ssh "$NODE" 'systemctl is-active --quiet kubelet || sudo -n systemctl start kubelet' ||
    die "Could not start the kubelet on ${NODE} (ssh or sudo error)."
  log "kubelet start requested on ${NODE}; waiting for the node to become Ready."
else
  log "No pending kubelet-down injection recorded on ${NODE}; kubelet left as it is. Checking node health."
fi

# Confirm recovery; verify.sh marks the state as recovered on success.
"${SCRIPT_DIR}/verify.sh" "$NODE"
