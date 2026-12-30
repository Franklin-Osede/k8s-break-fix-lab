#!/usr/bin/env bash
# Checks whether the cni-cross-node scenario has been fixed.
# Starts two fresh test pods, one on the target node and one on another worker,
# and checks HTTP traffic between them in BOTH directions, twice in a row.
# While the scenario's namespace exists, its client must also reach http://web:
# that is the task. After reset.sh has removed the namespace, only the traffic
# between nodes is checked.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last, else node01)
#   --once  observe once and answer now: one traffic check, no waiting for
#           recovery (the test pods still need to start). Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>      time to wait for working traffic (default 120)
#        VERIFY_POD_TIMEOUT=<seconds>  time to wait for the test pods to start,
#                                      image pull included (default 180)
# Exit:  0 recovered | 1 not fixed (traffic) | 2 connection/permission/setup error
#        A test pod that never starts is a setup error (2), never "not fixed".
set -euo pipefail

SCENARIO="cni-cross-node"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
POD_TIMEOUT="${VERIFY_POD_TIMEOUT:-180}"
INTERVAL=5
NS="default"
APP_NS="break-fix-app"
# Probe pods get a unique name and a label with this run's ID. They are created
# with "kubectl create" (fails if the name exists) and deleted only by that
# label, so verify.sh never touches a pod it did not create.
PROBE_ID="$(date +%s)-$$-${RANDOM}"
POD_A="break-fix-net-a-${PROBE_ID}"   # on the target node
POD_B="break-fix-net-b-${PROBE_ID}"   # on another worker
IMAGE="busybox:1.36"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$POD_TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_POD_TIMEOUT must be a whole number of seconds."

# Only ever look at (and create test pods in) the lab cluster, and never while
# another lab operation runs (reset.sh and selftest.sh already hold the lock;
# a standalone run, e.g. "random.sh check", takes it here).
require_lab_context
lab_lock
resolve_node "$SCENARIO" "$NODE"

if ! ready="$(node_ready_status "$NODE" 2>&1)"; then
  printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$ready" >&2
  exit 2
fi
if [[ "$ready" != "True" ]]; then
  printf 'NOT FIXED: node %s is not Ready (Ready=%s).\n' "$NODE" "${ready:-unknown}"
  exit 1
fi

OTHER="$(other_worker_node "$NODE")"
[[ -n "$OTHER" ]] || { printf 'ERROR: no other Ready worker node to test against.\n' >&2; exit 2; }

read_scenario_namespace "$APP_NS" "$SCENARIO"

# Test pods left by an earlier check whose cleanup failed or was interrupted.
delete_recorded_probes || {
  printf 'ERROR: cannot delete the test pods of an earlier check (recorded in %s).\n' "$PROBE_FILE" >&2
  exit 2
}
# Always remove this run's test pods (and only those), whatever happens. If that
# fails, their id stays recorded and the next verify deletes them.
trap 'delete_recorded_probes || true' EXIT
record_probe "$PROBE_ID" || { printf 'ERROR: cannot record the test pods.\n' >&2; exit 2; }

# Each test pod serves "ok" on port 8080 and has wget to call the other one.
test_pod() {
  cat <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: $1
  namespace: ${NS}
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
    k8s-break-fix-lab/probe: "${PROBE_ID}"
spec:
  nodeName: $2
  restartPolicy: Never
  terminationGracePeriodSeconds: 0
  containers:
  - name: net
    image: ${IMAGE}
    imagePullPolicy: IfNotPresent
    command: ["sh", "-c", "mkdir -p /www && echo ok >/www/index.html && exec httpd -f -p 8080 -h /www"]
YAML
}

# Fresh pods every run (unique names): an old pod could hide a fix that does
# not survive.
if ! { test_pod "$POD_A" "$NODE"; echo '---'; test_pod "$POD_B" "$OTHER"; } | kubectl create -f - >/dev/null; then
  printf 'ERROR: could not create the test pods.\n' >&2
  exit 2
fi

# Stage 1: the pods must start. This says nothing about the pod network yet.
if ! kubectl wait pod "$POD_A" "$POD_B" -n "$NS" --for=condition=Ready --timeout="${POD_TIMEOUT}s" >/dev/null 2>&1; then
  printf 'SETUP ERROR: the test pods did not start within %ss, so traffic was not tested.\n' "$POD_TIMEOUT" >&2
  kubectl get pod "$POD_A" "$POD_B" -n "$NS" \
    -o custom-columns='POD:.metadata.name,NODE:.spec.nodeName,PHASE:.status.phase,WAITING:.status.containerStatuses[0].state.waiting.reason' >&2 || true
  printf 'Raise VERIFY_POD_TIMEOUT if the image is still downloading.\n' >&2
  exit 2
fi

no_ip() { # <pod>: not having looked is an error, never "not fixed"
  printf 'ERROR: cannot read the IP of test pod %s, so traffic was not tested.\n' "$1" >&2
  exit 2
}
ip_a="$(kubectl get pod "$POD_A" -n "$NS" -o jsonpath='{.status.podIP}')" && [[ -n "$ip_a" ]] || no_ip "$POD_A"
ip_b="$(kubectl get pod "$POD_B" -n "$NS" -o jsonpath='{.status.podIP}')" && [[ -n "$ip_b" ]] || no_ip "$POD_B"

# Returns 0 if pod $1 gets exactly "ok" from IP $2 and wget exits 0 (a partial
# answer followed by an error is a failure).
reaches() {
  local o
  o="$(kubectl exec "$1" -n "$NS" -- wget -qO- -T 3 "http://${2}:8080/" 2>/dev/null)" || return 1
  [[ "$o" == ok ]]
}

# Stage 2: traffic. It gets its own TIMEOUT, so a slow image pull does not eat it.
deadline=$((SECONDS + TIMEOUT))
need=2
if ((ONCE == 1)); then
  deadline=$SECONDS
  need=1
fi
passes=0
while true; do
  a_to_b=fail
  b_to_a=fail
  reaches "$POD_A" "$ip_b" && a_to_b=ok
  reaches "$POD_B" "$ip_a" && b_to_a=ok
  app=ok
  if [[ "$NS_STATE" == ours ]] && ! client_gets_page "$APP_NS" web; then app=fail; fi

  if [[ "$a_to_b" == ok && "$b_to_a" == ok && "$app" == ok ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      # Not recovered until our own test pods are gone too.
      delete_recorded_probes || {
        printf 'ERROR: %s, but the test pods could not be deleted; run it again.\n' "traffic works" >&2
        exit 2
      }
      printf 'RECOVERED: pods on %s and %s reach each other in both directions.\n' "$NODE" "$OTHER"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    passes=0
  fi

  # Out of time, but only if the last check FAILED: a passing check always
  # gets to finish the stability run (otherwise a fix that lands right at the
  # deadline would be reported as "not fixed" while everything works).
  if ((SECONDS >= deadline && passes == 0)); then
    # A failed "kubectl exec" can also mean the API went away. Only report
    # "not fixed" (exit 1) if the API still answers; otherwise it is an error.
    if ! kubectl get --raw='/readyz' --request-timeout=5s >/dev/null 2>&1; then
      printf 'ERROR: the API server stopped answering during the traffic check.\n' >&2
      exit 2
    fi
    # /readyz is not enough: kubectl exec itself must work (permissions, kubelet).
    # A local command in each pod proves it without touching the pod network.
    for p in "$POD_A" "$POD_B"; do
      if ! kubectl exec "$p" -n "$NS" -- true >/dev/null 2>&1; then
        printf 'ERROR: kubectl exec into %s fails, so the traffic check proves nothing.\n' "$p" >&2
        exit 2
      fi
    done
    if [[ "$a_to_b" == ok && "$b_to_a" == ok ]]; then
      require_client_exec "$APP_NS"
      printf 'NOT FIXED: pods on different nodes reach each other, but client still cannot reach http://web.\n'
      exit 1
    fi
    printf 'NOT FIXED: pod traffic between %s and %s is broken (%s -> %s: %s, %s -> %s: %s).\n' \
      "$NODE" "$OTHER" "$NODE" "$OTHER" "$a_to_b" "$OTHER" "$NODE" "$b_to_a"
    exit 1
  fi
  sleep "$INTERVAL"
done
