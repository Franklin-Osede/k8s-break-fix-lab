#!/usr/bin/env bash
# Restores the healthy state for the kube-apiserver-misconfig scenario.
# Safe to run repeatedly. It restores the original manifest ONLY if the current
# file is exactly the one inject.sh wrote (same checksum). If the file has
# changed since (for example, you already fixed it by hand), it is left alone
# and a warning is printed; once the API server is proven healthy with it, only
# the injection records are removed (they would block every later inject).
# If the original manifest is in place but the API server does not come back, it
# restarts the kubelet once and checks again (see below).
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error).
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: this machine's hostname)
set -euo pipefail

SCENARIO="kube-apiserver-misconfig"
NODE="${1:-$(hostname)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

# The API server may be down: require_lab_context then checks the cluster's
# identity offline (the CA fingerprint recorded while the API answered).
require_lab_switch
require_lab_context

# With exit 11 it prints the checksum of the manifest it left alone.
# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since
# injection | 12 already the original (records removed).
# Every partial state an interrupted inject or reset can leave is handled:
# temporary files are removed; if the manifest equals the saved original, only
# the records go; if it equals the injected checksum, the original is put back
# through a staging file and one rename. Records are removed SHA first, so an
# interrupted removal leaves only the original copy, handled as "already the
# original" next time.
# The checksum is tested again right before the rename, so an edit made
# meanwhile is kept, and so are the records. (Test and rename are two steps: an
# edit in that instant would be lost.)
rc=0
seen="$(
  lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE'
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig
ORIG="$DIR/kube-apiserver.yaml.orig"
changed() { sha256sum "$MANIFEST" | awk '{print $1}'; exit 11; }
SHA="$DIR/injected.sha256"
STAGE="$DIR/kube-apiserver.yaml.restore"
rm -f "$DIR/kube-apiserver.yaml.k8s-break-fix-new" "$ORIG.tmp" "$SHA.tmp" "$STAGE"
[[ -f "$ORIG" || -f "$SHA" ]] || exit 10
actual="$(sha256sum "$MANIFEST" | awk '{print $1}')"
if [[ -f "$ORIG" && "$actual" == "$(sha256sum "$ORIG" | awk '{print $1}')" ]]; then
  rm -f "$SHA" "$ORIG"
  exit 12
fi
[[ -f "$ORIG" && -f "$SHA" && "$actual" == "$(cat "$SHA")" ]] || changed
cp -a "$ORIG" "$STAGE"
[[ "$(sha256sum "$MANIFEST" | awk '{print $1}')" == "$(cat "$SHA")" ]] || { rm -f "$STAGE"; changed; }
mv -fT "$STAGE" "$MANIFEST"
rm -f "$SHA" "$ORIG"
REMOTE
)" || rc=$?

changed=0
case "$rc" in
  0) log "Original kube-apiserver manifest restored on ${NODE}; the kubelet will recreate the pod." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11)
    changed=1
    log "WARNING: the manifest on ${NODE} changed since the injection; NOT restored, file left untouched."
    ;;
  12) log "The manifest on ${NODE} is already the original; injection records removed." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# verify.sh reports the health and decides the exit code. The API server can take
# a minute or two to come back. The state is marked below, after the cleanup.
log "Checking the API server:"
rc=0
verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?
# Seen on v1.37.2: a kubelet restarted while the API server was down kept running
# the old static pod and ignored the repaired manifest until its next restart. Only
# with the original manifest in place: with one that is still wrong, a restart here
# would bring that problem about.
if ((rc == 1 && changed == 0)) && state_is_pending "$SCENARIO" "$NODE"; then
  log "The manifest is the original, but the API server is not back. Restarting the kubelet on ${NODE} once and checking again."
  lab_on_node "$NODE" 'sudo -n bash -s' <<<'systemctl restart kubelet' ||
    die "Could not restart the kubelet on ${NODE} (ssh or sudo error)."
  rc=0
  verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?
fi
((rc == 0)) || exit "$rc"

# The checksum taken BEFORE the health check is tested again now: a manifest
# changed meanwhile was never proven to work, so its records must stay.
if ((changed == 1)); then
  [[ "$seen" =~ ^[0-9a-f]{64}$ ]] || die "Could not read the checksum of the changed manifest on ${NODE}; injection records kept."
  rc=0
  lab_on_node "$NODE" 'sudo -n bash -s' <<REMOTE || rc=$?
set -euo pipefail
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig
[[ "\$(sha256sum /etc/kubernetes/manifests/kube-apiserver.yaml | awk '{print \$1}')" == "${seen}" ]] || exit 7
rm -f "\$DIR/injected.sha256"
rm -f "\$DIR/kube-apiserver.yaml.orig"
REMOTE
  if ((rc == 7)); then
    log "WARNING: the manifest on ${NODE} changed again during the check; everything is kept so the next reset can check again."
    exit 1
  fi
  ((rc == 0)) || die "Could not remove the injection records on ${NODE} (exit ${rc})."
  log "The changed manifest works: kept as it is, injection records removed."
fi
state_mark_recovered "$SCENARIO" "$NODE"
exit 0
