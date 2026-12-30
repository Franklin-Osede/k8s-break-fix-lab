#!/usr/bin/env bash
# Checks whether the containerd-down scenario has been fixed.
# The node being Ready is not enough: containers that were already running can
# survive a containerd outage. So this also checks that the runtime answers and
# that a NEW pod can start on the node.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last, else node01)
#   --once  observe the node once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120)
# Exit:  0 recovered | 1 not fixed | 2 connection/permission error
set -euo pipefail

SCENARIO="containerd-down"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
INTERVAL=5
# The test pod gets a unique name and a label with this run's ID. It is created
# with "kubectl create" (fails if the name exists) and deleted only by that
# label, so verify.sh never touches a pod it did not create.
PROBE_ID="$(date +%s)-$$-${RANDOM}"
TEST_POD="break-fix-runtime-check-${PROBE_ID}"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

# Only ever look at (and create the test pod in) the lab cluster, and never
# while another lab operation runs (reset.sh and selftest.sh already hold the
# lock; a standalone run, e.g. "random.sh check", takes it here).
require_lab_context
lab_lock
resolve_node "$SCENARIO" "$NODE"

# Test pods left by an earlier check whose cleanup failed or was interrupted.
delete_recorded_probes || {
  printf 'ERROR: cannot delete the test pods of an earlier check (recorded in %s).\n' "$PROBE_FILE" >&2
  exit 2
}
# Always remove this run's test pod (and only that one), whatever happens. If
# that fails, its id stays recorded and the next verify deletes it.
trap 'delete_recorded_probes || true' EXIT

deadline=$((SECONDS + TIMEOUT))
((ONCE == 1)) && deadline=$SECONDS

# 1. Node Ready, both services active and the runtime answering.
while true; do
  if ! ready="$(node_ready_status "$NODE" 2>&1)"; then
    printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$ready" >&2
    exit 2
  fi
  if ! services="$(lab_ssh "$NODE" 'echo "$(systemctl is-active containerd) $(systemctl is-active kubelet) $(if ! sudo -n true 2>/dev/null; then echo no-sudo; elif ! sudo -n which crictl >/dev/null 2>&1; then echo no-crictl; elif sudo -n crictl info >/dev/null 2>&1; then echo cri-ok; else echo cri-down; fi)"' 2>&1)"; then
    printf 'ERROR: cannot reach node %s over ssh: %s\n' "$NODE" "$services" >&2
    exit 2
  fi
  read -r containerd kubelet cri <<<"$services"
  if [[ "$cri" == no-sudo ]]; then
    printf 'ERROR: passwordless sudo does not work on %s, so the runtime cannot be checked.\n' "$NODE" >&2
    exit 2
  fi
  if [[ "$cri" == no-crictl ]]; then
    printf 'ERROR: crictl is not installed on %s, so the runtime cannot be checked (see the prerequisites in README.md).\n' "$NODE" >&2
    exit 2
  fi

  if [[ "$ready" == "True" && "$containerd" == "active" && "$kubelet" == "active" && "$cri" == "cri-ok" ]]; then
    break
  fi
  if ((SECONDS >= deadline)); then
    printf 'NOT FIXED: node %s is not healthy (Ready=%s, containerd=%s, kubelet=%s, runtime=%s).\n' \
      "$NODE" "${ready:-unknown}" "${containerd:-unknown}" "${kubelet:-unknown}" "${cri:-unknown}"
    exit 1
  fi
  sleep "$INTERVAL"
done

# 2. A brand new pod must start on the node. Use the pause image, which is
#    always present on a kubeadm node, so no download from the internet is needed.
image="$(lab_ssh "$NODE" "sudo -n crictl images | awk '/pause/ {print \$1\":\"\$2; exit}'" 2>/dev/null || true)"
[[ -n "$image" ]] || { printf 'ERROR: could not find the pause image on %s.\n' "$NODE" >&2; exit 2; }

remaining=$((deadline - SECONDS))
((remaining > 10)) || remaining=10

record_probe "$PROBE_ID" || { printf 'ERROR: cannot record the test pod.\n' >&2; exit 2; }
if ! kubectl create -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: ${TEST_POD}
  namespace: default
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
    k8s-break-fix-lab/probe: "${PROBE_ID}"
spec:
  nodeName: ${NODE}
  restartPolicy: Never
  terminationGracePeriodSeconds: 0
  containers:
  - name: check
    image: ${image}
    imagePullPolicy: IfNotPresent
YAML
then
  printf 'ERROR: could not create the test pod.\n' >&2
  exit 2
fi

if kubectl wait pod "$TEST_POD" -n default --for=condition=Ready --timeout="${remaining}s" >/dev/null 2>&1; then
  # Not recovered until our own test pods are gone too.
  delete_recorded_probes || {
    printf 'ERROR: %s, but the test pods could not be deleted; run it again.\n' "the node works" >&2
    exit 2
  }
  printf 'RECOVERED: node %s is Ready and a new pod started on it.\n' "$NODE"
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# A failed wait can also be a lost connection or a refused watch. Only a pod that
# was read and is not Ready counts as "not fixed".
if ! pod_ready="$(kubectl get pod "$TEST_POD" -n default \
  -o jsonpath='{.status.phase}/{.status.conditions[?(@.type=="Ready")].status}' 2>&1)"; then
  printf 'ERROR: cannot read the test pod on %s, so the check proves nothing: %s\n' "$NODE" "$pod_ready" >&2
  exit 2
fi
if [[ "$pod_ready" == */True ]]; then
  printf 'ERROR: the test pod on %s is Ready, but waiting for it failed; run the check again.\n' "$NODE" >&2
  exit 2
fi
printf 'NOT FIXED: node %s is Ready, but a new pod could not start on it.\n' "$NODE"
exit 1
