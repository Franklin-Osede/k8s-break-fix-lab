#!/usr/bin/env bash
# Restores the healthy state for the kube-apiserver-misconfig scenario.
# Safe to run repeatedly. It restores the original manifest ONLY if the current
# file is exactly the one inject.sh wrote (same checksum). If the file has
# changed since (for example, you already fixed it by hand), it is left alone
# and a warning is printed.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error).
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: this machine's hostname)
set -euo pipefail

NODE="${1:-$(hostname)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

# No API-based checks here: the API server may be down.
require_lab_switch
require_lab_context

# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since injection.
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig

[[ -f "$DIR/injected.sha256" && -f "$DIR/kube-apiserver.yaml.orig" ]] || exit 10

expected="$(cat "$DIR/injected.sha256")"
actual="$(sha256sum "$MANIFEST" | awk '{print $1}')"
[[ "$actual" == "$expected" ]] || exit 11

cp -a "$DIR/kube-apiserver.yaml.orig" "$MANIFEST"
# The injection is undone: remove its records so a second reset is a no-op.
rm -f "$DIR/injected.sha256" "$DIR/kube-apiserver.yaml.orig"
REMOTE

case "$rc" in
  0) log "Original kube-apiserver manifest restored on ${NODE}; the kubelet will recreate the pod." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11) log "WARNING: the manifest on ${NODE} changed since the injection; NOT restored, file left untouched." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# verify.sh reports the health, decides the exit code and marks the state as
# recovered on success. The API server can take a minute or two to come back.
log "Checking the API server:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
