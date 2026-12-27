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

# The API server may be down: require_lab_context then checks the cluster's
# identity offline (the CA fingerprint recorded while the API answered).
require_lab_switch
require_lab_context

# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since
# injection | 12 already the original (records removed).
# Every partial state an interrupted inject or reset can leave is handled:
# temporary files are removed; if the manifest equals the saved original, only
# the records go; if it equals the injected checksum, the original is put back
# through a staging file and one rename. Records are removed SHA first, so an
# interrupted removal leaves only the original copy, handled as "already the
# original" next time.
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig
ORIG="$DIR/kube-apiserver.yaml.orig"
SHA="$DIR/injected.sha256"
STAGE="$DIR/kube-apiserver.yaml.restore"
rm -f "$DIR/kube-apiserver.yaml.k8s-break-fix-new" "$ORIG.tmp" "$SHA.tmp" "$STAGE"
[[ -f "$ORIG" || -f "$SHA" ]] || exit 10
actual="$(sha256sum "$MANIFEST" | awk '{print $1}')"
if [[ -f "$ORIG" && "$actual" == "$(sha256sum "$ORIG" | awk '{print $1}')" ]]; then
  rm -f "$SHA" "$ORIG"
  exit 12
fi
[[ -f "$ORIG" && -f "$SHA" && "$actual" == "$(cat "$SHA")" ]] || exit 11
cp -a "$ORIG" "$STAGE"
mv -fT "$STAGE" "$MANIFEST"
rm -f "$SHA" "$ORIG"
REMOTE

case "$rc" in
  0) log "Original kube-apiserver manifest restored on ${NODE}; the kubelet will recreate the pod." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11) log "WARNING: the manifest on ${NODE} changed since the injection; NOT restored, file left untouched." ;;
  12) log "The manifest on ${NODE} is already the original; injection records removed." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# verify.sh reports the health, decides the exit code and marks the state as
# recovered on success. The API server can take a minute or two to come back.
log "Checking the API server:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
