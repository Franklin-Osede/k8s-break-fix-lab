# Shared by inject.sh, verify.sh and reset.sh of kube-scheduler-misconfig.
# Sourced after scripts/lib.sh.
# shellcheck shell=bash

# Returns 0 every kube-scheduler pod is Running and Ready | 1 it is not (or there
# is none) | 2 could not look: an API error says nothing about the scheduler.
scheduler_ready() {
  local o
  o="$(kubectl -n kube-system get pods -l component=kube-scheduler \
    -o jsonpath='{range .items[*]}{.status.phase}|{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' 2>/dev/null)" || return 2
  [[ -n "$o" ]] && ! grep -vqxF 'Running|True' <<<"$o"
}

# The real proof: a NEW pod, without nodeName, gets a node. Pods that already
# run, or that somebody placed by hand with nodeName, prove nothing.
# The test pod is recorded first and deleted only by its own label (lib.sh).
# Returns 0 scheduled | 1 not scheduled within <seconds> | 2 could not look.
new_pod_is_scheduled() { # <seconds>
  local id name node="" read_ok=0 rc=1 deadline
  delete_recorded_probes || return 2
  id="$(date +%s)-$$-${RANDOM}"
  name="break-fix-scheduler-check-${id}"
  record_probe "$id" || return 2
  kubectl create -f - >/dev/null <<YAML || return 2
apiVersion: v1
kind: Pod
metadata:
  name: ${name}
  namespace: default
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
    k8s-break-fix-lab/probe: "${id}"
spec:
  restartPolicy: Never
  terminationGracePeriodSeconds: 0
  containers:
  - name: check
    image: busybox:1.36
    command: ["true"]
YAML
  deadline=$((SECONDS + $1))
  while true; do
    if node="$(kubectl -n default get pod "$name" -o jsonpath='{.spec.nodeName}' 2>/dev/null)"; then
      read_ok=1
      if [[ -n "$node" ]]; then rc=0; break; fi
    else
      # Only the last look counts: the pod may have got a node since the one before.
      read_ok=0
    fi
    ((SECONDS < deadline)) || break
    sleep 2
  done
  ((read_ok == 1)) || rc=2
  # Not finished until our own test pod is gone too.
  delete_recorded_probes || return 2
  return "$rc"
}

# Waits until the scheduler has been Ready for <stable> seconds and places a new
# pod. Returns 0 it works | 1 it does not within <timeout> | 2 could not look. A
# failed read is retried until the deadline; if the last one failed too, it is 2.
wait_for_scheduler() { # <timeout> <stable>
  local deadline=$((SECONDS + $1)) since="" rc look
  while true; do
    look=0
    scheduler_ready || look=$?
    if ((look == 0)); then
      [[ -n "$since" ]] || since=$SECONDS
      if ((SECONDS - since >= $2)); then
        rc=0
        new_pod_is_scheduled 20 || rc=$?
        ((rc == 1)) || return "$rc"
        since=""
      fi
    else
      since=""
    fi
    # A stability window in progress may finish after the deadline. One bad look, or
    # a new pod that stays Pending, ends it.
    if ((SECONDS >= deadline)); then
      ((look != 2)) || return 2
      [[ -n "$since" ]] || return 1
    fi
    sleep 2
  done
}
