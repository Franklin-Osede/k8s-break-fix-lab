#!/usr/bin/env bash
# Checks whether the kubelet-misconfig scenario has been fixed.
# A single Ready reading is not enough: a crash-looping kubelet can briefly look
# fine. The node must be Ready, the kubelet active and its API must accept the API
# server (kubectl logs and exec depend on it), and all of that must STAY so for
# VERIFY_STABLE seconds without systemd restarting the kubelet.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last, else node01)
#   --once  answer now, without waiting for recovery: two readings INTERVAL
#           seconds apart, both healthy with no kubelet restart in between
#           (a crash-looping kubelet can look fine for a single reading).
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 90)
#        VERIFY_STABLE=<seconds>   how long it must stay healthy (default 20)
#        VERIFY_INTERVAL=<seconds> time between readings (default 5; tests use 1)
# Exit:  0 recovered | 1 not fixed | 2 connection/permission error
set -euo pipefail

SCENARIO="kubelet-misconfig"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-90}"
STABLE="${VERIFY_STABLE:-20}"
INTERVAL="${VERIFY_INTERVAL:-5}"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$STABLE" =~ ^[0-9]+$ ]] || die "VERIFY_STABLE must be a whole number of seconds."
[[ "$INTERVAL" =~ ^[1-9][0-9]*$ ]] || die "VERIFY_INTERVAL must be a whole number of seconds, at least 1."

# Read-only, but still only ever look at the lab cluster (exits 2 otherwise).
require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock
resolve_node "$SCENARIO" "$NODE"

# Prints "<ActiveState> <NRestarts>" for the kubelet on the node.
kubelet_info() {
  lab_ssh "$NODE" 'echo "$(systemctl show kubelet -p ActiveState --value) $(systemctl show kubelet -p NRestarts --value)"'
}

# Does the kubelet accept the API server? Ready does not prove it: the node reports
# its own status, but logs, exec and metrics go from the API server to the kubelet.
kubelet_api_ok() {
  local answer
  answer="$(kubectl get --raw "/api/v1/nodes/${NODE}/proxy/healthz" --request-timeout=10s 2>/dev/null)" && [[ "$answer" == ok ]]
}

deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  STABLE=$INTERVAL
  deadline=$SECONDS
fi
stable_since=""
last_run=""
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

  api=unknown
  if [[ "$ready" == "True" && "$active" == "active" ]]; then
    api=ok
    if ! kubelet_api_ok; then
      # The kubelet refused, or the API server itself went away? Only the first
      # says something about the repair.
      if ! again="$(node_ready_status "$NODE" 2>&1)"; then
        printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$again" >&2
        exit 2
      fi
      api=failed
    fi
  fi

  if [[ "$api" == ok ]]; then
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

  # Out of time, but the healthy run in progress may finish its stability window.
  # Otherwise a fix landing just before the deadline would be reported as "not
  # fixed" while healthy. There is no limit in seconds, because a slow reading
  # would use it up; the run ends as soon as one reading is bad or the kubelet
  # restarted.
  if ((SECONDS >= deadline)); then
    [[ -n "$stable_since" && "${last_run:-$stable_since}" == "$stable_since" ]] || break
    last_run="$stable_since"
  fi
  sleep "$INTERVAL"
done

if [[ "$api" == failed ]]; then
  printf 'NOT FIXED: node %s is Ready, but the API server cannot use its kubelet, so kubectl logs and exec fail for its pods.\n' "$NODE"
  exit 1
fi
printf 'NOT FIXED: node %s did not stay healthy for %ss within %ss (Ready=%s, kubelet=%s).\n' \
  "$NODE" "$STABLE" "$TIMEOUT" "${ready:-unknown}" "${active:-unknown}"
exit 1
