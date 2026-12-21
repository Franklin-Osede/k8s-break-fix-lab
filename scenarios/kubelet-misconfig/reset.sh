#!/usr/bin/env bash
# Restores the healthy state for the kubelet-misconfig scenario.
# Safe to run repeatedly. It restores the original config.yaml ONLY if the
# current file is exactly the one inject.sh wrote (same checksum). If the file
# is already back to the original (fixed by hand), only the records are
# removed. If it changed in any other way, it is left alone with a warning.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error). It reports
# node health, NOT whether the file was restored: exit 0 after a checksum
# warning means the node is healthy with a file this script did not write.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default node: node01)
set -euo pipefail

NODE="${1:-node01}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
require_worker_node "$NODE"

# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since injection
#                    12 already back to the original (fixed by hand), records removed.
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
CONFIG=/var/lib/kubelet/config.yaml
DIR=/var/lib/k8s-break-fix/kubelet-misconfig

[[ -f "$DIR/injected.sha256" && -f "$DIR/config.yaml.orig" ]] || exit 10

expected="$(cat "$DIR/injected.sha256")"
actual="$(sha256sum "$CONFIG" | awk '{print $1}')"
if [[ "$actual" != "$expected" ]]; then
  if [[ "$actual" == "$(sha256sum "$DIR/config.yaml.orig" | awk '{print $1}')" ]]; then
    rm -f "$DIR/injected.sha256" "$DIR/config.yaml.orig"
    exit 12
  fi
  exit 11
fi

cp -a "$DIR/config.yaml.orig" "$CONFIG"
systemctl restart kubelet
# The injection is undone: remove its records so a second reset is a no-op.
rm -f "$DIR/injected.sha256" "$DIR/config.yaml.orig"
REMOTE

case "$rc" in
  0) log "Original config.yaml restored on ${NODE} and kubelet restarted." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11) log "WARNING: config.yaml on ${NODE} changed since the injection; NOT restored, file left untouched." ;;
  12) log "config.yaml on ${NODE} is already back to the original (fixed by hand)." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# The restore result above is separate from node health: verify.sh reports the
# health and decides the exit code (0 healthy, 1 not healthy, 2 error). It also
# marks the state as recovered on success.
log "Checking node health on ${NODE}:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
