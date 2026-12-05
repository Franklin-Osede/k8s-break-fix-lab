#!/usr/bin/env bash
# Checks whether the kubelet-misconfig scenario has been fixed.
# A single Ready reading is not enough: a crash-looping kubelet can briefly look
# fine. The node must be Ready, the kubelet active, and both must STAY that way
# for VERIFY_STABLE seconds without systemd restarting the kubelet.
# Usage: ./verify.sh [node]   (default node: node01)
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 90)
#        VERIFY_STABLE=<seconds>   how long it must stay healthy (default 20)
# Exit:  0 recovered | 1 not fixed | 2 connection/permission error
set -euo pipefail

SCENARIO="kubelet-misconfig"
NODE="${1:-node01}"
TIMEOUT="${VERIFY_TIMEOUT:-90}"
STABLE="${VERIFY_STABLE:-20}"
INTERVAL=5

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$STABLE" =~ ^[0-9]+$ ]] || die "VERIFY_STABLE must be a whole number of seconds."

# Read-only, but still only ever look at the lab cluster (exits 2 otherwise).
require_lab_context

# Prints "<ActiveState> <NRestarts>" for the kubelet on the node.
kubelet_info() {
  lab_ssh "$NODE" 'echo "$(systemctl show kubelet -p ActiveState --value) $(systemctl show kubelet -p NRestarts --value)"'
}

deadline=$((SECONDS + TIMEOUT))
stable_since=""
restarts_at_start=""
while true; do
  # Any failure here means we cannot tell: connection or RBAC problem.
  if ! ready="$(node_ready_status "$NODE" 2>&1)"; then
    printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$ready" >&2
    exit 2
  fi
  if ! info="$(kubelet_info 2>&1)"; then
    printf 'ERROR: cannot reach node %s over ssh: %s\n' "$NODE" "$info" >&2
    exit 2
  fi
  read -r active restarts <<<"$info"

  if [[ "$ready" == "True" && "$active" == "active" ]]; then
    if [[ -z "$stable_since" || "$restarts" != "$restarts_at_start" ]]; then
      # First healthy reading, or systemd restarted the kubelet: start counting again.
      stable_since=$SECONDS
      restarts_at_start="$restarts"
    elif ((SECONDS - stable_since >= STABLE)); then
      printf 'RECOVERED: node %s is Ready and its kubelet has been running for %ss.\n' "$NODE" "$STABLE"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    stable_since=""
  fi

  ((SECONDS < deadline)) || break
  sleep "$INTERVAL"
done

printf 'NOT FIXED: node %s did not stay healthy for %ss within %ss (Ready=%s, kubelet=%s).\n' \
  "$NODE" "$STABLE" "$TIMEOUT" "${ready:-unknown}" "${active:-unknown}"
exit 1
