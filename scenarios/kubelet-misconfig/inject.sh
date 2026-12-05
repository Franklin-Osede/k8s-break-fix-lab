#!/usr/bin/env bash
# Breaks the target node for the kubelet-misconfig scenario.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for the failure to show (default 90)
set -euo pipefail

SCENARIO="kubelet-misconfig"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-90}"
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

# Record the attempt BEFORE touching the node, so an interrupted or failed
# injection (e.g. ssh drops) is still visible and recoverable.
state_write "$SCENARIO" "$NODE" injecting

# On the node, as root:
#   1. keep a copy of the original config.yaml (outside /tmp, survives reboots),
#   2. point authentication.x509.clientCAFile to a file that does not exist,
#   3. store the checksum of the modified file, so reset.sh only ever undoes
#      exactly what this script did,
#   4. restart the kubelet so it reads the broken config.
# Remote exit codes: 0 ok | 3 field not found | 4 config already broken.
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
CONFIG=/var/lib/kubelet/config.yaml
DIR=/var/lib/k8s-break-fix/kubelet-misconfig

current="$(awk '$1 == "clientCAFile:" {print $2; exit}' "$CONFIG")"
[[ -n "$current" ]] || { echo "clientCAFile not found in $CONFIG" >&2; exit 3; }
[[ -f "$current" ]] || { echo "clientCAFile ($current) is already missing" >&2; exit 4; }

mkdir -p "$DIR"
chmod 700 "$DIR"
cp -a "$CONFIG" "$DIR/config.yaml.orig"

broken="${current}x"
sed -i "s|^\([[:space:]]*clientCAFile:[[:space:]]*\).*\$|\1${broken}|" "$CONFIG"
grep -q "clientCAFile: ${broken}\$" "$CONFIG" || { echo "edit did not apply" >&2; exit 3; }

sha256sum "$CONFIG" | awk '{print $1}' >"$DIR/injected.sha256"
systemctl restart kubelet
REMOTE

if ((rc != 0)); then
  state_write "$SCENARIO" "$NODE" failed
  die "Injection failed on ${NODE} (remote exit ${rc}). Run ./reset.sh ${NODE} to restore."
fi

# Only mark the scenario active once the failure is really visible:
# the kubelet is not running (crash loop) or the node is no longer Ready.
log "Config changed on ${NODE}; waiting up to ${TIMEOUT}s for the failure to show."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  sleep "$INTERVAL"
  kubelet_state="$(lab_ssh "$NODE" 'systemctl is-active kubelet' 2>/dev/null || true)"
  ready="$(node_ready_status "$NODE" 2>/dev/null || true)"
  if [[ "$kubelet_state" != "active" || "$ready" != "True" ]]; then
    state_write "$SCENARIO" "$NODE" active
    log "Injection complete on ${NODE} (kubelet: ${kubelet_state:-unknown}, Ready: ${ready:-unknown})."
    exit 0
  fi
done

state_write "$SCENARIO" "$NODE" failed
die "Config changed on ${NODE}, but no failure was seen within ${TIMEOUT}s. Run ./reset.sh ${NODE} to restore."
