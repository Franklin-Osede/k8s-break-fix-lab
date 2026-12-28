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
require_offline_identity
require_no_active_injection
require_control_plane_node "$NODE"
kubectl get --raw='/readyz' --request-timeout=5s >/dev/null 2>&1 ||
  die "The API server is not healthy; refusing to inject."

# Record the attempt BEFORE touching the node, so an interrupted or failed
# injection is still visible and recoverable.
state_write "$SCENARIO" "$NODE" injecting

# On the node, as root, in an order that survives an interruption after any
# line (reset.sh recovers every partial state):
#   1. copy the original manifest, and build the broken one from that copy
#      OUTSIDE /etc/kubernetes/manifests (the kubelet runs every file in that
#      folder): --etcd-servers renamed to --etcd-server, a flag that does not
#      exist (the YAML stays valid; the kube-apiserver binary refuses to start),
#   2. record the original manifest and the checksum of the broken one, each
#      written to a temporary name and renamed, so a record is whole or absent,
#   3. check that nobody changed the manifest meanwhile, and swap the broken one
#      in with one rename. (Check and rename are two steps: a change in that
#      instant would be lost from the manifest.)
# The kubelet notices the change on its own and recreates the static pod.
# Remote exit codes: 0 ok | 3 flag not found | 4 manifest already broken |
#                    5 records of an earlier injection exist (run reset.sh) |
#                    6 the manifest changed meanwhile.
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
DIR=/var/lib/k8s-break-fix/kube-apiserver-misconfig
ORIG="$DIR/kube-apiserver.yaml.orig"
SHA="$DIR/injected.sha256"
NEW="$DIR/kube-apiserver.yaml.k8s-break-fix-new"
[[ -f "$MANIFEST" ]] || { echo "$MANIFEST not found" >&2; exit 3; }
if [[ -e "$SHA" || -e "$ORIG" ]]; then echo "records of an earlier injection exist in $DIR; run reset.sh first" >&2; exit 5; fi
mkdir -p "$DIR"
chmod 700 "$DIR"
cp -a "$MANIFEST" "$ORIG.tmp"
grep -q -- '- --etcd-server=' "$ORIG.tmp" && { rm -f "$ORIG.tmp"; echo "manifest already has --etcd-server" >&2; exit 4; }
grep -q -- '- --etcd-servers=' "$ORIG.tmp" || { rm -f "$ORIG.tmp"; echo "--etcd-servers not found in $MANIFEST" >&2; exit 3; }
cp -a "$ORIG.tmp" "$NEW"
sed -i 's|^\([[:space:]]*- --etcd-server\)s=|\1=|' "$NEW"
grep -q -- '- --etcd-server=' "$NEW" || { rm -f "$NEW" "$ORIG.tmp"; echo "edit did not apply" >&2; exit 3; }
mv -fT "$ORIG.tmp" "$ORIG"
sha256sum "$NEW" | awk '{print $1}' >"$SHA.tmp"
mv -fT "$SHA.tmp" "$SHA"
cmp -s "$MANIFEST" "$ORIG" || { rm -f "$NEW" "$SHA" "$ORIG"; echo "the manifest changed meanwhile" >&2; exit 6; }
mv -fT "$NEW" "$MANIFEST"
REMOTE

if ((rc != 0)); then
  state_write "$SCENARIO" "$NODE" failed
  die "Injection failed on ${NODE} (exit ${rc}). Run ./reset.sh ${NODE} to restore."
fi

# Only mark the scenario active on evidence of exactly this break: the API
# server does not answer AND its newest container failed on the bad flag.
# Any other reason for /readyz to fail is not this injection. (On the real
# cluster the new container appears some 30 s after the manifest change;
# until then the newest log is the old API server shutting down.)
# The text counts only if every command that produced it succeeded.
flag_rejected() {
  local o
  o="$(lab_on_node "$NODE" 'set -o pipefail; id="$(sudo -n crictl ps -a --name kube-apiserver -l -q)" && [ -n "$id" ] && sudo -n crictl logs "$id" 2>&1 | tail -n 20' 2>/dev/null)" || return 1
  grep -q 'unknown flag: --etcd-server' <<<"$o"
}
log "Manifest changed on ${NODE}; waiting up to ${TIMEOUT}s for the API server to fail on the bad flag."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  sleep "$INTERVAL"
  if ! kubectl get --raw='/readyz' --request-timeout=5s >/dev/null 2>&1 && flag_rejected; then
    state_write "$SCENARIO" "$NODE" active
    log "Injection complete on ${NODE} (API server not answering: unknown flag --etcd-server)."
    exit 0
  fi
done

state_write "$SCENARIO" "$NODE" failed
die "Manifest changed on ${NODE}, but no evidence within ${TIMEOUT}s that the API server fails on the bad flag. Run ./reset.sh ${NODE} to restore."
