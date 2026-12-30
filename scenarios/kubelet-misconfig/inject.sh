#!/usr/bin/env bash
# Breaks the target node for the kubelet-misconfig scenario.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for the node to become NotReady (default 120)
set -euo pipefail

SCENARIO="kubelet-misconfig"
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

# Record the attempt BEFORE touching the node, so an interrupted or failed
# injection (e.g. ssh drops) is still visible and recoverable.
state_write "$SCENARIO" "$NODE" injecting

# On the node, as root. The records are written BEFORE config.yaml changes,
# so an interruption at any line leaves a state reset.sh can undo:
#   1. build the broken file next to config.yaml (clientCAFile -> a file that
#      does not exist) without touching config.yaml,
#   2. record the original config and the checksum of the broken file, each
#      written to a temporary name and renamed, so a record is whole or absent,
#   3. record when the broken config goes live (swapped_at, node clock, UTC):
#      the drill reads the kubelet journal only from this time on, so a log
#      line from an earlier injection never counts as evidence,
#   4. swap the broken file in with one atomic rename,
#   5. restart the kubelet so it reads the broken config.
# Remote exit codes: 0 ok | 3 field not found | 4 config already broken
#                    5 records of an earlier injection exist (run reset.sh first,
#                      so its saved original config is never overwritten)
#                    6 config.yaml changed meanwhile (kept; nothing broken).
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
CONFIG=/var/lib/kubelet/config.yaml
NEW="${CONFIG}.k8s-break-fix-new"
DIR=/var/lib/k8s-break-fix/kubelet-misconfig

[[ -e "$DIR/injected.sha256" || -e "$DIR/config.yaml.orig" || -e "$DIR/swapped_at" ]] && { echo "records of an earlier injection exist in $DIR" >&2; exit 5; }

current="$(awk '$1 == "clientCAFile:" {print $2; exit}' "$CONFIG")"
[[ -n "$current" ]] || { echo "clientCAFile not found in $CONFIG" >&2; exit 3; }
[[ -f "$current" ]] || { echo "clientCAFile ($current) is already missing" >&2; exit 4; }

mkdir -p "$DIR"
chmod 700 "$DIR"
broken="${current}x"
# Both files come from ONE copy, and it is compared with the live file again right
# before the swap, so an edit made meanwhile is kept.
cp -a "$CONFIG" "$DIR/config.yaml.orig.tmp"
cp -a "$DIR/config.yaml.orig.tmp" "$NEW"
sed -i "s|^\([[:space:]]*clientCAFile:[[:space:]]*\).*\$|\1${broken}|" "$NEW"
grep -q "clientCAFile: ${broken}\$" "$NEW" || { rm -f "$NEW" "$DIR/config.yaml.orig.tmp"; echo "edit did not apply" >&2; exit 3; }

mv -fT "$DIR/config.yaml.orig.tmp" "$DIR/config.yaml.orig"
sha256sum "$NEW" | awk '{print $1}' >"$DIR/injected.sha256.tmp"
mv -fT "$DIR/injected.sha256.tmp" "$DIR/injected.sha256"
date -u '+%Y-%m-%d %H:%M:%S UTC' >"$DIR/swapped_at.tmp"
mv -fT "$DIR/swapped_at.tmp" "$DIR/swapped_at"

cmp -s "$CONFIG" "$DIR/config.yaml.orig" || {
  rm -f "$NEW" "$DIR/injected.sha256" "$DIR/config.yaml.orig" "$DIR/swapped_at"
  echo "config.yaml changed meanwhile" >&2
  exit 6
}
mv -fT "$NEW" "$CONFIG"
systemctl restart kubelet
REMOTE

if ((rc != 0)); then
  state_write "$SCENARIO" "$NODE" failed
  die "Injection failed on ${NODE} (remote exit ${rc}). Run ./reset.sh ${NODE} to restore."
fi

# Only mark the scenario active once the node is really NotReady: the kubelet
# crash-loops within seconds, but the node keeps reporting Ready for ~40s.
# (Marking it active on the first kubelet restart left a window where the
# node still looked healthy.)
config_is_injected() {
  lab_ssh "$NODE" 'sudo -n bash -s' <<'CHECK'
set -euo pipefail
live="$(sha256sum /var/lib/kubelet/config.yaml | awk '{print $1}')"
recorded="$(cat /var/lib/k8s-break-fix/kubelet-misconfig/injected.sha256)"
[[ -n "$live" && "$live" == "$recorded" ]]
CHECK
}
log "${NODE} changed; waiting up to ${TIMEOUT}s for the node to become NotReady."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  sleep "$INTERVAL"
  # NotReady alone could have another cause: the config must (still) be the
  # injected one. A failed read of either is no evidence.
  if node_not_ready_status "$NODE" >/dev/null && config_is_injected; then
    state_write "$SCENARIO" "$NODE" active
    log "Injection complete. Check your fix with ./verify.sh, or give up with ./reset.sh."
    exit 0
  fi
done

state_write "$SCENARIO" "$NODE" failed
die "Config changed on ${NODE}, but the break could not be confirmed within ${TIMEOUT}s (node NotReady with the injected config). Run ./reset.sh ${NODE} to restore."
