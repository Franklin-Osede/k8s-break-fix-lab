#!/usr/bin/env bash
# Breaks the scheduler for the kube-scheduler-misconfig scenario.
# Run it ON the control-plane node. It targets the control plane, never a worker.
# Deploys "web" with one replica (it must start: the scheduler works), points the
# scheduler at a kubeconfig that does not exist, then scales web to two: the old
# pod keeps running and the new one stays Pending.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default: this machine's hostname)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="kube-scheduler-misconfig"
NODE="${1:-$(hostname)}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
INTERVAL=3
NS="break-fix-app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-scheduler.sh
source "${SCRIPT_DIR}/lib-scheduler.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

# Safety first: opt-in switch, right cluster, nothing pending, control plane only.
require_lab_switch
require_lab_context
require_no_active_injection
require_control_plane_node "$NODE"
scheduler_ready || die "The scheduler is not healthy (or could not be read); refusing to inject."
require_namespace_absent "$NS"

# Record the attempt BEFORE changing anything.
state_write "$SCENARIO" "$NODE" injecting

fail() {
  state_write "$SCENARIO" "$NODE" failed
  die "$* Run ./reset.sh ${NODE} to restore."
}

# 1. The workload, and the baseline: one replica, placed by a working scheduler.
create_owned_namespace "$NS" "$SCENARIO" || fail "Could not create namespace ${NS} (it may already exist)."
# "create", not "apply": a Deployment that somebody else made is never adopted. Its
# UID, returned by the creation, ties the later patch to this very object.
web_uid="$(
  kubectl create -f - -o jsonpath='{.metadata.uid}' <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: ${NS}
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
YAML
)" || fail "Could not create the workload."
[[ "$web_uid" =~ $UID_FORMAT ]] || fail "The web Deployment was created without a valid UID."
log "Waiting up to ${TIMEOUT}s for the first web pod."
kubectl -n "$NS" rollout status deployment/web --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The web Deployment did not become ready, even before the injection."

# 2. On the node, as root, in an order that survives an interruption after any
# line (reset.sh recovers every partial state), as in Lab 4:
#   a. record the original manifest,
#   b. build the broken one from that copy, OUTSIDE /etc/kubernetes/manifests
#      (the kubelet runs every file in that folder), and record its checksum,
#   c. check that nobody changed the manifest meanwhile, and swap the broken one
#      in with one rename. (The check and the rename are two steps: a change in
#      that instant would be lost from the manifest.)
# Records are written to a temporary name and renamed: whole or absent.
# Remote exit codes: 0 ok | 3 flag not found exactly once | 4 changed meanwhile |
#                    5 records of an earlier injection exist (run reset.sh).
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-scheduler.yaml
DIR=/var/lib/k8s-break-fix/kube-scheduler-misconfig
ORIG="$DIR/kube-scheduler.yaml.orig"
SHA="$DIR/injected.sha256"
NEW="$DIR/kube-scheduler.yaml.k8s-break-fix-new"
[[ -f "$MANIFEST" ]] || { echo "$MANIFEST not found" >&2; exit 3; }
if [[ -e "$SHA" || -e "$ORIG" ]]; then echo "records of an earlier injection exist in $DIR; run reset.sh first" >&2; exit 5; fi
mkdir -p "$DIR"
chmod 700 "$DIR"
cp -a "$MANIFEST" "$ORIG.tmp"
[[ "$(grep -cE '^ *- --kubeconfig=/etc/kubernetes/scheduler\.conf$' "$ORIG.tmp")" == 1 ]] || { rm -f "$ORIG.tmp"; echo "--kubeconfig=/etc/kubernetes/scheduler.conf not found exactly once" >&2; exit 3; }
cp -a "$ORIG.tmp" "$NEW"
sed -i 's|^\( *- --kubeconfig=\)/etc/kubernetes/scheduler\.conf$|\1/etc/kubernetes/kube-scheduler.conf|' "$NEW"
mv -fT "$ORIG.tmp" "$ORIG"
sha256sum "$NEW" | awk '{print $1}' >"$SHA.tmp"
mv -fT "$SHA.tmp" "$SHA"
cmp -s "$MANIFEST" "$ORIG" || { rm -f "$NEW" "$SHA" "$ORIG"; echo "the manifest changed meanwhile" >&2; exit 4; }
mv -fT "$NEW" "$MANIFEST"
REMOTE
((rc == 0)) || fail "Injection failed on ${NODE} (exit ${rc})."

# 3. Evidence that exactly this break took effect: the newest scheduler
# container failed because it cannot find that kubeconfig. The text counts only
# if every command that produced it (ssh, crictl ps, crictl logs) succeeded.
path_rejected() {
  local o
  o="$(lab_on_node "$NODE" 'set -o pipefail; id="$(sudo -n crictl ps -a --name kube-scheduler -l -q)" && [ -n "$id" ] && sudo -n crictl logs "$id" 2>&1 | tail -n 20' 2>/dev/null)" || return 1
  grep -qE '/etc/kubernetes/kube-scheduler\.conf: no such file or directory' <<<"$o"
}
log "Manifest changed on ${NODE}; waiting up to ${TIMEOUT}s for the scheduler to fail on it."
deadline=$((SECONDS + TIMEOUT))
until path_rejected; do
  ((SECONDS < deadline)) || fail "No evidence within ${TIMEOUT}s that the scheduler fails on the wrong kubeconfig path."
  sleep "$INTERVAL"
done

# 4. The symptom: scale web to two. The patch tests the value it replaces, and the
# UID: another Deployment that took the name is never scaled.
kubectl -n "$NS" patch deployment web --type json \
  -p "[{\"op\":\"test\",\"path\":\"/metadata/uid\",\"value\":\"${web_uid}\"},{\"op\":\"test\",\"path\":\"/spec/replicas\",\"value\":1},{\"op\":\"replace\",\"path\":\"/spec/replicas\",\"value\":2}]" >/dev/null ||
  fail "Could not scale the web Deployment (did somebody change or replace it?)."

# Exactly one pod runs and one is Pending, without a node and without a
# PodScheduled condition: no scheduler has even looked at it. And web is still
# the Deployment created above, with the two replicas set above.
new_pod_ignored() {
  local o
  o="$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.uid}|{.spec.replicas}' 2>/dev/null)" || return 1
  [[ "$o" == "${web_uid}|2" ]] || return 1
  o="$(kubectl -n "$NS" get pods -l app=web \
    -o jsonpath='{range .items[*]}{.status.phase}|{.spec.nodeName}|{.status.conditions[?(@.type=="PodScheduled")].status}{"\n"}{end}' 2>/dev/null)" || return 1
  [[ "$(grep -c . <<<"$o")" == 2 ]] && grep -qxF 'Pending||' <<<"$o" && grep -qE '^Running\|.+\|True$' <<<"$o"
}
deadline=$((SECONDS + TIMEOUT))
until new_pod_ignored && path_rejected; do
  ((SECONDS < deadline)) || fail "The manifest was changed, but no new web pod is waiting for a scheduler."
  sleep "$INTERVAL"
done

state_write "$SCENARIO" "$NODE" active
log "Injection complete: the scheduler cannot start and a new web pod stays Pending."
