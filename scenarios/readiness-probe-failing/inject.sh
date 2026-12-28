#!/usr/bin/env bash
# Breaks the web Deployment for the readiness-probe-failing scenario.
# Deploys the shared client/web workload on two different workers, with a
# readiness probe on "/", checks that it works, then points the probe at a path
# nginx answers with 404 (/healthz). The new web pod runs, but never becomes
# Ready, so the Service has no ready endpoint.
# The Deployment uses strategy Recreate: with RollingUpdate and one replica,
# the old (Ready) pod would keep serving and nothing would break.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="readiness-probe-failing"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
NS="break-fix-app"
# The probe path after the break. reset.sh only undoes exactly this value.
BROKEN_PATH=/healthz

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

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

# The namespace is shared by the scenarios that start from "client cannot reach
# web". Never reuse or delete one that is already there.
require_namespace_absent "$NS"

# Record the attempt BEFORE changing anything.
state_write "$SCENARIO" "$NODE" injecting

fail() {
  state_write "$SCENARIO" "$NODE" failed
  die "$* Run ./reset.sh ${NODE} to restore."
}

# 1. The workload: same shape as the other scenarios of this family, plus a
# readiness probe. The namespace first, exclusively: never adopt one.
create_owned_namespace "$NS" "$SCENARIO" || fail "Could not create namespace ${NS} (it may already exist)."
# "create", not "apply": an object that somebody else made is never adopted.
created="$(
  kubectl create -f - -o jsonpath='{.kind}|{.metadata.uid}{"\n"}' <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: ${NS}
spec:
  replicas: 1
  strategy:
    type: Recreate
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
        readinessProbe:
          httpGet:
            path: /
            port: 80
          periodSeconds: 2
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
)" || fail "Could not create the workload."
web_uid="$(created_uid Deployment <<<"$created")" || fail "The web Deployment was created without a valid UID."

log "Waiting up to ${TIMEOUT}s for the workload to start (web on ${OTHER}, client on ${NODE})."
kubectl -n "$NS" rollout status deployment/web --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The web Deployment did not become ready."
kubectl -n "$NS" wait pod client --for=condition=Ready --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The client pod did not become ready."

# Returns 0 if the client gets the whole nginx page from host $1: kubectl exec
# (so wget) exits 0 AND the page is the nginx one.
page_ok() {
  local page
  page="$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://$1/" 2>/dev/null)" || return 1
  grep -q 'Welcome to nginx' <<<"$page"
}

# Returns 0 if the client gets the nginx page through the Service name.
# Any failure (also a kubectl/API error) returns 1: fine for the baseline,
# where only success counts.
client_reaches_web() {
  page_ok web
}

# 2. Baseline: the Service must work BEFORE we break it.
deadline=$((SECONDS + TIMEOUT))
until client_reaches_web; do
  ((SECONDS < deadline)) || fail "The client cannot reach http://web even before the injection."
  sleep 3
done
log "Baseline OK: client on ${NODE} reaches http://web (pod on ${OTHER})."

cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')" && [[ -n "$cluster_ip" ]] ||
  fail "Could not read the ClusterIP of Service web."

# 3. The break: the readiness probe asks for a path nginx does not serve. The
#    patch tests the UID of the Deployment created above and the original path, so
#    a change made meanwhile is kept. (Not the
#    resourceVersion: the Deployment's status changes on its own.)
kubectl -n "$NS" patch deployment web --type json \
  -p "[{\"op\":\"test\",\"path\":\"/metadata/uid\",\"value\":\"${web_uid}\"},{\"op\":\"test\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"/\"},{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"${BROKEN_PATH}\"}]" >/dev/null ||
  fail "Could not patch the web Deployment (did its probe change, or was it replaced?)."

# Returns 0 only on positive evidence that the break works: wget ran in the
# client and the ClusterIP refused the connection (the wording seen on the real
# cluster). A refusal by 127.0.0.1 is a DNS answer, not this break (run
# readiness-probe-failing-20261227T115938Z), and a kubectl exec or API error is
# never evidence.
client_refused() {
  client_error_is "$NS" web "wget: can't connect to remote host (${cluster_ip}): Connection refused"
}

# Returns 0 once the rollout has settled in the broken state: the ONLY web pod
# (none terminating) has the broken probe, is Running and is not Ready. Seen on
# the real cluster (run readiness-probe-failing-20261227T113617Z): with the
# Recreate strategy the Service has no endpoint while the old pod is gone and
# the new one is still ContainerCreating, so wget is refused before the probe
# has anything to do with it. A failed read is never "settled".
broken_pod_settled() {
  local o
  o="$(kubectl -n "$NS" get pods -l app=web \
    -o jsonpath='{range .items[*]}{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}|{.metadata.deletionTimestamp}|{.spec.containers[0].readinessProbe.httpGet.path}{"\n"}{end}' 2>/dev/null)" || return 1
  [[ "$o" == "Running|False||${BROKEN_PATH}" ]]
}

# Returns 0 if only the probe is wrong: asked directly, the web pod serves the
# nginx page and answers the probe path with 404. An app that does not answer
# is not Ready either, but it is a different problem.
app_ok_probe_404() {
  local ip o rc=0
  ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}' 2>/dev/null)" || return 1
  [[ -n "$ip" ]] || return 1
  page_ok "$ip" || return 1
  o="$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://${ip}${BROKEN_PATH}" 2>&1)" || rc=$?
  # wget must have failed, and with a 404.
  ((rc != 0)) && grep -qE 'server returned error: HTTP/1\.[01] 404' <<<"$o"
}

# Returns 0 if the probe path of that same Deployment is exactly the injected
# one. The text counts only if kubectl succeeded.
path_is_broken() {
  local o
  o="$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.uid}|{.spec.template.spec.containers[0].readinessProbe.httpGet.path}' 2>/dev/null)" || return 1
  [[ "$o" == "${web_uid}|${BROKEN_PATH}" ]]
}

# 4. Only mark the scenario active once the broken pod runs, alone and not
# Ready, nginx itself works and answers 404 to the probe, the name resolves on
# every CoreDNS pod, and the ClusterIP refuses.
deadline=$((SECONDS + TIMEOUT))
until broken_pod_settled && app_ok_probe_404 && service_resolves_everywhere "$NS" web "$cluster_ip" && client_refused && path_is_broken; do
  ((SECONDS < deadline)) || fail "The probe was changed, but the break could not be confirmed (the only web pod must be Running and not Ready, serve nginx directly and answer ${BROKEN_PATH} with 404, web must resolve to ${cluster_ip}, and ${cluster_ip} must refuse the client)."
  sleep 3
done

state_write "$SCENARIO" "$NODE" active
log "Injection complete: the web pod runs, but its readiness probe asks for ${BROKEN_PATH}, which nginx answers with 404."
