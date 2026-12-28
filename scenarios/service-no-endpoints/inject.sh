#!/usr/bin/env bash
# Breaks the web Service for the service-no-endpoints scenario.
# Deploys the shared client/web workload on two different workers, checks that
# it works, then changes the Service selector so it matches no pod.
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="service-no-endpoints"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
NS="break-fix-app"
# The selector after the break. reset.sh only undoes exactly this value.
BROKEN_SELECTOR='{"app":"webapp"}'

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

# 1. The workload: same shape as the other scenarios of this family.
# The namespace first, exclusively: never adopt one that already exists.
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
)" || fail "Could not create the workload."
web_uid="$(created_uid Service <<<"$created")" || fail "The web Service was created without a valid UID."

log "Waiting up to ${TIMEOUT}s for the workload to start (web on ${OTHER}, client on ${NODE})."
kubectl -n "$NS" rollout status deployment/web --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The web Deployment did not become ready."
kubectl -n "$NS" wait pod client --for=condition=Ready --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
  fail "The client pod did not become ready."

web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')" && [[ -n "$web_ip" ]] ||
  fail "Could not read the web pod IP."
cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')" && [[ -n "$cluster_ip" ]] ||
  fail "Could not read the ClusterIP of Service web."

# 2. Baseline: the Service must work BEFORE we break it.
deadline=$((SECONDS + TIMEOUT))
until client_gets_page "$NS" web && service_resolves_everywhere "$NS" web "$cluster_ip"; do
  ((SECONDS < deadline)) || fail "The client cannot reach http://web, or web does not resolve to ${cluster_ip} on every CoreDNS pod, even before the injection."
  sleep 3
done
log "Baseline OK: client on ${NODE} reaches http://web (pod on ${OTHER})."

# 3. The break: point the Service selector at a label no pod has. Read and
#    patch are tied together (resourceVersion and the original selector), so a
#    change made in between makes the API reject the patch. The UID ties both to
#    the Service created above.
svc="$(kubectl -n "$NS" get service web -o jsonpath='{.metadata.resourceVersion}|{.spec.selector}')" ||
  fail "Could not read the web Service."
[[ "${svc#*|}" == '{"app":"web"}' ]] || fail "The web Service selector is not the original one (${svc#*|})."
kubectl -n "$NS" patch service web --type json \
  -p "[{\"op\":\"test\",\"path\":\"/metadata/uid\",\"value\":\"${web_uid}\"},{\"op\":\"test\",\"path\":\"/metadata/resourceVersion\",\"value\":\"${svc%%|*}\"},{\"op\":\"test\",\"path\":\"/spec/selector\",\"value\":{\"app\":\"web\"}},{\"op\":\"replace\",\"path\":\"/spec/selector\",\"value\":${BROKEN_SELECTOR}}]" >/dev/null ||
  fail "Could not patch the web Service (did it change since it was read?)."

# Returns 0 if the selector of that same Service is exactly the injected one. The
# text counts only if kubectl succeeded.
selector_is_broken() {
  local o
  o="$(kubectl -n "$NS" get service web -o jsonpath='{.metadata.uid}|{.spec.selector}' 2>/dev/null)" || return 1
  [[ "$o" == "${web_uid}|${BROKEN_SELECTOR}" ]]
}

# Returns 0 if the EndpointSlices of web were read and none has a ready endpoint.
no_ready_endpoints() {
  local o
  o="$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' 2>/dev/null)" || return 1
  ! grep -q '^true$' <<<"$o"
}

# 4. Only mark the scenario active on evidence of exactly this break: the
#    Service has no ready endpoint, the web pod still answers directly, and the
#    ClusterIP itself refuses the client. An API error is never evidence.
deadline=$((SECONDS + TIMEOUT))
until no_ready_endpoints && client_gets_page "$NS" "$web_ip" &&
  client_error_is "$NS" web "wget: can't connect to remote host (${cluster_ip}): Connection refused" &&
  selector_is_broken; do
  ((SECONDS < deadline)) || fail "The Service was changed, but the break could not be confirmed (selector ${BROKEN_SELECTOR}, no ready endpoint, the web pod answering directly, and ${cluster_ip} refusing the client)."
  sleep 3
done

state_write "$SCENARIO" "$NODE" active
log "Injection complete: the web Service selector matches no pod, so it has no endpoints."
