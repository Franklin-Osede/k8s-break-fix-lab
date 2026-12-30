#!/usr/bin/env bash
# Restores the healthy state for the containerd-down scenario.
# Safe to run repeatedly. Uses `systemctl start` only: it never enables a
# service, so a containerd that was disabled before the scenario stays disabled.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="containerd-down"
NODE="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"
require_worker_node "$NODE"

# Start containerd only if this scenario's injection is still pending on this node:
# a containerd somebody else stopped is not ours to start.
if state_is_pending "$SCENARIO" "$NODE"; then
  lab_ssh "$NODE" 'systemctl is-active --quiet containerd || sudo -n systemctl start containerd' ||
    die "Could not start containerd on ${NODE} (ssh or sudo error)."
  log "containerd start requested on ${NODE}; checking node health."
else
  log "No pending containerd-down injection recorded on ${NODE}; containerd left as it is. Checking node health."
fi

# Confirm recovery; verify.sh also removes its test pod and marks the state
# as recovered on success.
"${SCRIPT_DIR}/verify.sh" "$NODE"
