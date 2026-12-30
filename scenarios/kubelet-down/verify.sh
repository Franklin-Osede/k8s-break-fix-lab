#!/usr/bin/env bash
# Checks whether the kubelet-down scenario has been fixed.
# Both must be true: the kubelet service is active on the node, and the node
# is Ready. Ready alone is not enough: it lags behind the kubelet by ~40s.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last, else node01)
#   --once  observe once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  how long to wait for recovery (default 60)
# Exit:  0 recovered | 1 not fixed | 2 connection/permission error
set -euo pipefail

SCENARIO="kubelet-down"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-60}"
INTERVAL=5

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

# Read-only, but still only ever look at the lab cluster (exits 2 otherwise).
require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock
resolve_node "$SCENARIO" "$NODE"

deadline=$((SECONDS + TIMEOUT))
((ONCE == 1)) && deadline=$SECONDS
while true; do
  # Any kubectl or ssh failure means we cannot tell: exit 2, never "not fixed".
  if ! status="$(node_ready_status "$NODE" 2>&1)"; then
    printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$status" >&2
    exit 2
  fi
  if ! kubelet="$(lab_ssh "$NODE" 'systemctl is-active kubelet || true' 2>&1)"; then
    printf 'ERROR: cannot reach node %s over ssh: %s\n' "$NODE" "$kubelet" >&2
    exit 2
  fi

  if [[ "$status" == "True" && "$kubelet" == "active" ]]; then
    printf 'RECOVERED: node %s is Ready and its kubelet is active.\n' "$NODE"
    state_mark_recovered "$SCENARIO" "$NODE"
    exit 0
  fi

  ((SECONDS < deadline)) || break
  sleep "$INTERVAL"
done

printf 'NOT FIXED: node %s is not healthy (Ready=%s, kubelet=%s).\n' "$NODE" "${status:-unknown}" "${kubelet:-unknown}"
exit 1
