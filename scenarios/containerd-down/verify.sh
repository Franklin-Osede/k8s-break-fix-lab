#!/usr/bin/env bash
# Checks whether the containerd-down scenario has been fixed.
# The node being Ready is not enough: containers that were already running can
# survive a containerd outage. So this also checks that the runtime answers and
# that a NEW pod can start on the node.
# Usage: ./verify.sh [node]   (default node: node01)
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120)
# Exit:  0 recovered | 1 not fixed | 2 connection/permission error
set -euo pipefail

SCENARIO="containerd-down"
NODE="${1:-node01}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
INTERVAL=5
TEST_POD="break-fix-runtime-check"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

# Only ever look at (and create the test pod in) the lab cluster.
require_lab_context

# Always remove the test pod, whatever happens.
cleanup() { kubectl delete pod "$TEST_POD" -n default --ignore-not-found --wait=false >/dev/null 2>&1 || true; }
trap cleanup EXIT

deadline=$((SECONDS + TIMEOUT))

# 1. Node Ready, both services active and the runtime answering.
while true; do
  if ! ready="$(node_ready_status "$NODE" 2>&1)"; then
    printf 'ERROR: cannot read node %s: %s\n' "$NODE" "$ready" >&2
    exit 2
  fi
  if ! services="$(lab_ssh "$NODE" 'echo "$(systemctl is-active containerd) $(systemctl is-active kubelet) $(sudo -n crictl info >/dev/null 2>&1 && echo cri-ok || echo cri-down)"' 2>&1)"; then
    printf 'ERROR: cannot reach node %s over ssh: %s\n' "$NODE" "$services" >&2
    exit 2
  fi
  read -r containerd kubelet cri <<<"$services"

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

cleanup
remaining=$((deadline - SECONDS))
((remaining > 10)) || remaining=10

if ! kubectl apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: ${TEST_POD}
  namespace: default
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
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
  printf 'RECOVERED: node %s is Ready and a new pod started on it.\n' "$NODE"
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

printf 'NOT FIXED: node %s is Ready, but a new pod could not start on it.\n' "$NODE"
exit 1
