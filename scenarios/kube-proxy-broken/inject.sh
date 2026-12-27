#!/usr/bin/env bash
# Breaks Service traffic from one worker for the kube-proxy-broken scenario.
# kube-proxy (mode iptables on the lab cluster, checked 2026-12-27) writes the
# Service rules on every node. inject.sh adds an affinity to the kube-proxy
# DaemonSet so it no longer runs on [node], waits until that pod is gone, THEN
# creates the shared client/web workload. kube-proxy leaves its old rules
# behind, so Services that already existed still work from [node]; the new
# Service web has no rules there, while web, its endpoints and the pod network
# are fine.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="kube-proxy-broken"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
NS="break-fix-app"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-kube-proxy.sh
source "${DIR}/lib-kube-proxy.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

# Safety first: opt-in switch, right cluster, nothing pending, worker only.
require_lab_switch
require_lab_context
require_no_active_injection
require_worker_node "$NODE"
require_node_ready "$NODE"

OTHER="$(other_worker_node "$NODE")"
[[ -n "$OTHER" ]] || die "No other Ready worker node found; this scenario needs two workers."
require_worker_node "$OTHER"

if kubectl get namespace "$NS" >/dev/null 2>&1; then
  die "Namespace ${NS} already exists (from an earlier run). Run 'scripts/random.sh reset' or that scenario's reset.sh first."
fi
# Only ever add an affinity to a DaemonSet that has none, so reset.sh can
# remove exactly what was added. A failed read is an error, never "none".
# Everything comes from ONE read; the patch below is applied only if the
# DaemonSet is still at that resourceVersion.
read_daemonset || die "Cannot read the kube-proxy DaemonSet (is the API server reachable?)."
[[ -z "$DS_AFF" ]] || die "The kube-proxy DaemonSet already has an affinity (${DS_AFF}); refusing to change it."
[[ -z "$DS_OWNER" ]] || die "The kube-proxy DaemonSet still has the mark of an earlier injection (${OWNER_KEY}: ${DS_OWNER}). Run ./reset.sh ${NODE} first."
ready="$(kube_proxy_ready_on "$NODE")" || die "Cannot list the kube-proxy pods."
[[ "$ready" == True ]] || die "kube-proxy is not running and Ready on ${NODE}; refusing to inject."

# Record the attempt BEFORE changing anything.
state_write "$SCENARIO" "$NODE" injecting

fail() {
  state_write "$SCENARIO" "$NODE" failed
  die "$* Run ./reset.sh ${NODE} to restore."
}

# 1. The break: kube-proxy must not run on NODE. The affinity and the ownership
# mark go in one patch, applied only if nobody changed the DaemonSet since it
# was read: a rejected patch leaves neither, so it never claims ownership.
# The resourceVersion test guarantees the generation is still DS_GEN when the
# patch is applied, and the patch changes the spec once: it becomes DS_GEN + 1.
owner_id="$(date -u +%Y%m%dT%H%M%SZ)-$$-${RANDOM}_g$((DS_GEN + 1))"
printf '%s\n' "$owner_id" >"${MARK_FILE}.tmp" && mv -f "${MARK_FILE}.tmp" "$MARK_FILE" ||
  fail "Could not record the ownership mark."
kubectl -n kube-system patch daemonset kube-proxy --type json \
  -p "$(add_affinity_patch "$NODE" "$owner_id" "$DS_RV")" >/dev/null ||
  fail "Could not patch the kube-proxy DaemonSet (did it change since it was read?)."

log "kube-proxy DaemonSet patched; waiting up to ${TIMEOUT}s for its pod on ${NODE} to go away."
deadline=$((SECONDS + TIMEOUT))
while true; do
  if ready="$(kube_proxy_ready_on "$NODE" 2>/dev/null)" && [[ -z "$ready" ]]; then break; fi
  ((SECONDS < deadline)) || fail "The kube-proxy pod on ${NODE} did not go away."
  sleep 3
done
kubectl -n kube-system rollout status daemonset/kube-proxy --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "kube-proxy did not finish rolling out on the other nodes."

# 2. The workload, created only now, so NODE never gets rules for Service web.
create_owned_namespace "$NS" "$SCENARIO" || fail "Could not create namespace ${NS} (it may already exist)."
kubectl apply -f - >/dev/null <<YAML || fail "Could not create the workload."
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
      nodeSelector:
        kubernetes.io/hostname: ${OTHER}
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: web
  namespace: ${NS}
spec:
  selector:
    app: web
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: v1
kind: Pod
metadata:
  name: client
  namespace: ${NS}
  labels:
    app: client
spec:
  nodeName: ${NODE}
  terminationGracePeriodSeconds: 0
  containers:
  - name: busybox
    image: busybox:1.36
    command: ["sh", "-c", "while true; do sleep 3600; done"]
YAML

log "Waiting up to ${TIMEOUT}s for the workload to start (web on ${OTHER}, client on ${NODE})."
kubectl -n "$NS" rollout status deployment/web --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The web Deployment did not become ready."
kubectl -n "$NS" wait pod client --for=condition=Ready --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The client pod did not become ready."
web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')" ||
  fail "Could not read the web pod IP."
cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')" ||
  fail "Could not read the ClusterIP of Service web."

# 3. Only mark the scenario active on evidence of exactly this break: the web
# pod answers directly (app and pod network are fine), every CoreDNS pod
# resolves the full name to the ClusterIP, and both the ClusterIP and the name "web" time out (no
# rule on this node). Seen on the real cluster: right after the Service is
# created, "web" can briefly resolve to 127.0.0.1 (the upstream DNS answers
# the bare name "web." with 127.0.0.1, and CoreDNS may still cache NXDOMAIN
# for the new name); a refused connection to 127.0.0.1 is NOT this break, so
# wait it out. A kubectl/API error is never evidence either.
pod_ok() {
  local page
  page="$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://${web_ip}/" 2>/dev/null)" || return 1
  grep -q 'Welcome to nginx' <<<"$page"
}
times_out() { # <host>
  grep -qx 'wget: download timed out' <<<"$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://$1/" 2>&1 || true)"
}
# Returns 0 if the DaemonSet still has exactly our affinity and mark, and its
# spec has not changed since the patch.
still_injected() {
  read_daemonset 2>/dev/null && [[ "$DS_OWNER" == "$owner_id" && "$DS_GEN" == "$(owner_generation "$owner_id")" ]] &&
    same_json "$DS_AFF" "$(injected_affinity "$NODE")"
}
deadline=$((SECONDS + TIMEOUT))
until pod_ok && service_resolves_everywhere "$NS" web "$cluster_ip" && times_out "$cluster_ip" && times_out web && still_injected; do
  ((SECONDS < deadline)) || fail "Could not confirm the break (the web pod must answer directly, web.${NS}.svc.cluster.local resolve to ${cluster_ip}, both ${cluster_ip} and web time out, and the injected affinity still be in place)."
  sleep 3
done

state_write "$SCENARIO" "$NODE" active
log "Injection complete: kube-proxy does not run on ${NODE}, so ${NODE} has no rules for the new Service web."
