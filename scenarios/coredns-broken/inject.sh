#!/usr/bin/env bash
# Breaks cluster DNS for the coredns-broken scenario.
# Deploys the shared client/web workload on two different workers, checks that
# it works by name, then puts a typo in the CoreDNS configuration ("kubernets"
# for "kubernetes") and replaces the CoreDNS pods: the new pods cannot parse
# the Corefile and crash, so the kube-dns Service has no endpoints and names
# fail inside the cluster. Nothing leaves the cluster, so the symptom does not
# depend on the DNS of the host network. (An earlier design changed the zone
# name instead. On the reference cluster, "web" then resolved to 127.0.0.1;
# the suspected, unconfirmed cause is that CoreDNS forwarded cluster names to
# upstream DNS, which answers differently on each network.)
# Run it ON the control plane (it keeps a copy of the original Corefile there).
# Usage: K8S_BREAK_FIX_LAB=1 ./inject.sh [node]   (default node: node01)
# Env:   INJECT_TIMEOUT=<seconds>  how long to wait for each stage (default 120)
set -euo pipefail

SCENARIO="coredns-broken"
NODE="${1:-node01}"
TIMEOUT="${INJECT_TIMEOUT:-120}"
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-coredns.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-coredns.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "INJECT_TIMEOUT must be a whole number of seconds."

DIR="${STATE_DIR}/${SCENARIO}"
ORIG="${DIR}/Corefile.orig"
BROKEN="${DIR}/Corefile.injected"
SHA="${DIR}/injected.sha256"
LIVE="${DIR}/Corefile.live"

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

mkdir -p "$DIR"
chmod 700 "$DIR"
read_corefile "$LIVE" || die "Cannot read the CoreDNS ConfigMap."
grep -q 'kubernetes cluster\.local ' "$LIVE" || {
  # A record from an earlier run whose change is still live gets a better message.
  [[ -f "$SHA" && "$(file_sha "$LIVE")" == "$(cat "$SHA")" ]] &&
    die "The CoreDNS change from an earlier injection is still live. Run ./reset.sh first."
  die "The CoreDNS Corefile has no 'kubernetes cluster.local' block; refusing to inject."
}
# Any record left is stale: the Corefile was read, and it is not the broken one.
rm -f "$ORIG" "$BROKEN" "$SHA"

state_write "$SCENARIO" "$NODE" injecting

fail() {
  state_write "$SCENARIO" "$NODE" failed
  die "$* Run ./reset.sh ${NODE} to restore."
}

# 1. The workload: same shape as the other scenarios of this family.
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

cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')" && [[ -n "$cluster_ip" ]] ||
  fail "Could not read the ClusterIP of Service web."

# 2. Baseline: the name must work BEFORE we break DNS.
deadline=$((SECONDS + TIMEOUT))
until client_gets_page "$NS" web && service_resolves_everywhere "$NS" web "$cluster_ip"; do
  ((SECONDS < deadline)) || fail "The client cannot reach http://web, or web does not resolve to ${cluster_ip} on every CoreDNS pod, even before the injection."
  sleep 3
done
log "Baseline OK: client on ${NODE} reaches http://web (pod on ${OTHER})."

# 3. The break. Everything reset.sh needs is written to disk BEFORE the
#    cluster changes: the exact original Corefile and the checksum of the
#    broken one. If this script is interrupted at any point after the patch,
#    reset.sh can still recognise the change and restore the original.
read_corefile "$ORIG" || fail "Could not save the Corefile."
sed 's/kubernetes cluster\.local /kubernets cluster.local /' "$ORIG" >"$BROKEN"
cmp -s "$ORIG" "$BROKEN" && fail "The Corefile edit did not apply."
file_sha "$BROKEN" >"${SHA}.tmp"
mv -f "${SHA}.tmp" "$SHA"

if ! write_corefile "$BROKEN" "$CF_RV"; then
  # Rejected (somebody changed the ConfigMap), or applied and the answer lost?
  # Only drop the records if a new read proves our change is not there;
  # otherwise reset.sh needs them.
  if read_corefile "$LIVE" && [[ "$(file_sha "$LIVE")" != "$(cat "$SHA")" ]]; then
    rm -f "$ORIG" "$BROKEN" "$SHA"
  fi
  fail "Could not patch the CoreDNS ConfigMap (did it change since it was read?)."
fi

# The live Corefile must now be exactly the broken one we recorded.
read_corefile "$LIVE" || fail "Cannot read the CoreDNS ConfigMap after the patch."
[[ "$(file_sha "$LIVE")" == "$(cat "$SHA")" ]] || fail "The live Corefile does not match the recorded change."

# Running CoreDNS pods would ignore an invalid Corefile (their reload plugin
# keeps the last good one). Replacing them makes the new config take effect:
# the new pods fail to parse it and crash.
kubectl -n kube-system delete pod -l k8s-app=kube-dns --wait=false >/dev/null ||
  fail "Could not replace the CoreDNS pods."

# Confirm the break itself, not only its symptom: no ready endpoints behind
# kube-dns AND a replacement CoreDNS pod that has already crashed. Otherwise
# the client could fail briefly while pods are being replaced, and the scenario
# would be marked active before the bad Corefile was ever loaded.
dns_endpoints_gone() {
  local o
  o="$(kubectl -n kube-system get endpointslices -l kubernetes.io/service-name=kube-dns \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  ! grep -q '^true$' <<<"$o"
}
coredns_crashed() {
  local o
  o="$(kubectl -n kube-system get pods -l k8s-app=kube-dns \
    -o jsonpath='{range .items[*]}{.status.containerStatuses[0].restartCount}{"\n"}{end}')" || return 1
  grep -qE '^[1-9][0-9]*$' <<<"$o"
}
deadline=$((SECONDS + TIMEOUT))
until dns_endpoints_gone && coredns_crashed; do
  ((SECONDS < deadline)) || fail "CoreDNS did not start crashing on the broken Corefile within ${TIMEOUT}s."
  sleep 3
done
log "CoreDNS is crashing on the broken Corefile and kube-dns has no ready endpoints."

# 4. Only mark the scenario active on evidence that only the name fails: wget
#    ran in the client and could not resolve "web", while the ClusterIP answers,
#    and the Corefile is still exactly the injected one.
corefile_is_broken() {
  read_corefile "$LIVE" 2>/dev/null && [[ "$(file_sha "$LIVE")" == "$(cat "$SHA")" ]]
}
deadline=$((SECONDS + TIMEOUT))
until client_error_is "$NS" web "wget: bad address 'web'" && client_gets_page "$NS" "$cluster_ip" && corefile_is_broken; do
  ((SECONDS < deadline)) || fail "CoreDNS was broken, but the break could not be confirmed (web must not resolve from the client, ${cluster_ip} must answer, and the Corefile must still be the injected one)."
  sleep 3
done

rm -f "$LIVE"
state_write "$SCENARIO" "$NODE" active
log "Injection complete: CoreDNS cannot parse its Corefile, so cluster names do not resolve."
