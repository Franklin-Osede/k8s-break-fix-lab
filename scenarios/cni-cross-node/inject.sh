#!/usr/bin/env bash
# Breaks pod traffic between nodes for the cni-cross-node scenario.
# Deploys a small client/web workload on two different workers, checks that it
# works, then breaks the pod network on the target node only.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="cni-cross-node"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

# Safety first: opt-in switch, right cluster, nothing pending, worker only.
require_lab_switch
require_lab_context
require_no_active_injection
require_worker_node "$NODE"
require_node_ready "$NODE"

# The web pod needs a second, healthy worker.
OTHER="$(other_worker_node "$NODE")"
[[ -n "$OTHER" ]] || die "No other Ready worker node found; this scenario needs two workers."
require_worker_node "$OTHER"

# The scenario is written for Flannel with the VXLAN backend.
lab_ssh "$NODE" 'ip -d link show flannel.1 2>/dev/null | grep -q vxlan' ||
  die "No Flannel VXLAN device (flannel.1) on ${NODE}; this scenario needs Flannel with VXLAN."

# The namespace is shared by the scenarios that start from "client cannot reach
# web". Never reuse or delete one that is already there: it belongs to an
# earlier run, which its own reset.sh must clean up first.
if kubectl get namespace "$NS" >/dev/null 2>&1; then
  die "Namespace ${NS} already exists (from an earlier run). Run 'scripts/random.sh reset' or that scenario's reset.sh first."
fi

# Record the attempt BEFORE changing anything, so reset.sh can clean up even
# after an interrupted injection.
state_write "$SCENARIO" "$NODE" injecting

fail() {
  state_write "$SCENARIO" "$NODE" failed
  die "$* Run ./reset.sh ${NODE} to restore."
}

# 1. The workload: web on the other worker, client on the target node.
# The namespace first, exclusively: never adopt one that already exists.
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

WEB_IP="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"
[[ -n "$WEB_IP" ]] || fail "Could not read the web pod IP."

CLUSTER_IP="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')" && [[ -n "$CLUSTER_IP" ]] ||
  fail "Could not read the ClusterIP of Service web."

# 2. Baseline: traffic between nodes must work BEFORE we break it, otherwise
#    the cluster was already broken and the scenario would be misleading.
#    Every CoreDNS pod must know the name too (it cannot be asked afterwards).
deadline=$((SECONDS + TIMEOUT))
until client_gets_page "$NS" "$WEB_IP" && service_resolves_everywhere "$NS" web "$CLUSTER_IP"; do
  ((SECONDS < deadline)) || fail "The client cannot reach the web pod, or web does not resolve to ${CLUSTER_IP} on every CoreDNS pod, even before the injection."
  sleep 3
done
log "Baseline OK: client on ${NODE} reaches web (${WEB_IP}) on ${OTHER}."

# 3. The break, on the target node only, as root:
#    drop inbound packets on the UDP port that Flannel uses for its VXLAN
#    overlay. The port is read from the flannel.1 device (8472 by default,
#    but configurable). The rule carries the neutral comment "node-hardening",
#    so reset.sh can remove exactly this rule and nothing else. The port is
#    stored BEFORE the rule is added, so an interrupted run is still resettable.
#    A record left by a run that was fixed by hand (rule gone) is cleared.
#    iptables -C exits 1 when there is no such rule; any other error means "could
#    not look", never "no rule".
# Remote exit codes: 0 ok | 3 flannel.1 or its port not found | 4 rule already active
#                    5 the firewall could not be read.
rc=0
port="$(
  lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE'

set -euo pipefail
DIR=/var/lib/k8s-break-fix/cni-cross-node
COMMENT=node-hardening

rm -f "$DIR/port.tmp"
if [[ -f "$DIR/port" ]]; then
  old="$(cat "$DIR/port")"
  [[ "$old" =~ ^[0-9]+$ ]] || { echo "the record $DIR/port is not a port" >&2; exit 5; }
  c=0
  iptables -w 5 -C INPUT -p udp --dport "$old" -m comment --comment "$COMMENT" -j DROP 2>/dev/null || c=$?
  case "$c" in
    0) echo "the rule from a previous injection is still active" >&2; exit 4 ;;
    1) rm -f "$DIR/port" ;;
    *) echo "iptables -C failed (exit $c)" >&2; exit 5 ;;
  esac
fi

port="$(ip -d link show flannel.1 2>/dev/null | grep -o 'dstport [0-9]*' | awk '{print $2}')"
[[ "$port" =~ ^[0-9]+$ ]] || { echo "could not read the VXLAN port of flannel.1" >&2; exit 3; }

mkdir -p "$DIR"
chmod 700 "$DIR"
echo "$port" >"$DIR/port.tmp"
mv -f "$DIR/port.tmp" "$DIR/port"
iptables -w 5 -I INPUT 1 -p udp --dport "$port" -m comment --comment "$COMMENT" -j DROP
echo "$port"
REMOTE
)" || rc=$?

((rc == 0)) || fail "Injection failed on ${NODE} (exit ${rc})."

# 4. Only mark the scenario active on evidence of this break: wget ran in the
#    client and its request to the web pod timed out (dropped, not refused).
deadline=$((SECONDS + TIMEOUT))
until client_error_is "$NS" "$WEB_IP" "wget: download timed out"; do
  ((SECONDS < deadline)) || fail "The rule was added on ${NODE}, but the break could not be confirmed (the client's request to ${WEB_IP} must time out)."
  sleep 3
done

state_write "$SCENARIO" "$NODE" active
log "Injection complete on ${NODE}: inbound VXLAN (UDP ${port}) is dropped there, so pod traffic between ${NODE} and other nodes fails in both directions."
