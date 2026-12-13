#!/usr/bin/env bash
# Breaks the API server for the kube-apiserver-misconfig scenario.
# Run it ON the control-plane node. It targets the control plane, never a worker.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default: this machine's hostname)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for the API to go down (default 120)
set -euo pipefail

SCENARIO="kube-apiserver-misconfig"
NODE="${1:-$(hostname)}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
INTERVAL=5

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

# Safety first: opt-in switch, right cluster, nothing pending, control plane only.
require_lab_switch
require_lab_context
require_no_active_injection
require_control_plane_node "$NODE"
kubectl get --raw='/readyz' --request-timeout=5s >/dev/null 2>&1 ||
  die "The API server is not healthy; refusing to inject."

# Record the attempt BEFORE touching the node, so an interrupted or failed
# injection is still visible and recoverable.
state_write "$SCENARIO" "$NODE" injecting

# On the node, as root:
#   1. keep a copy of the original manifest OUTSIDE /etc/kubernetes/manifests
#      (the kubelet would try to run any file left in that folder),
#   2. rename --etcd-servers to --etcd-server, a flag that does not exist
#      (the YAML stays valid; the kube-apiserver binary refuses to start),
#   3. store the checksum of the modified file, so reset.sh only ever undoes
#      exactly what this script did.
# The kubelet notices the change on its own and recreates the static pod.
# Remote exit codes: 0 ok | 3 flag not found | 4 manifest already broken.
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig

[[ -f "$MANIFEST" ]] || { echo "$MANIFEST not found" >&2; exit 3; }
grep -q -- '- --etcd-server=' "$MANIFEST" && { echo "manifest already has --etcd-server" >&2; exit 4; }
grep -q -- '- --etcd-servers=' "$MANIFEST" || { echo "--etcd-servers not found in $MANIFEST" >&2; exit 3; }

mkdir -p "$DIR"
chmod 700 "$DIR"
cp -a "$MANIFEST" "$DIR/kube-apiserver.yaml.orig"

sed -i 's|^\([[:space:]]*- --etcd-server\)s=|\1=|' "$MANIFEST"
grep -q -- '- --etcd-server=' "$MANIFEST" || { echo "edit did not apply" >&2; exit 3; }

sha256sum "$MANIFEST" | awk '{print $1}' >"$DIR/injected.sha256"
REMOTE

if ((rc != 0)); then
  state_write "$SCENARIO" "$NODE" failed
  die "Injection failed on ${NODE} (exit ${rc}). Run ./reset.sh ${NODE} to restore."
fi

# Only mark the scenario active once the API server has really gone away.
log "Manifest changed on ${NODE}; waiting up to ${TIMEOUT}s for the API server to stop answering."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  sleep "$INTERVAL"
  if ! kubectl get --raw='/readyz' --request-timeout=5s >/dev/null 2>&1; then
    state_write "$SCENARIO" "$NODE" active
    log "Injection complete on ${NODE} (API server not answering)."
    exit 0
  fi
done

state_write "$SCENARIO" "$NODE" failed
die "Manifest changed on ${NODE}, but the API server kept answering for ${TIMEOUT}s. Run ./reset.sh ${NODE} to restore."
