# Shared by inject.sh, verify.sh, reset.sh and drill.sh of kube-proxy-broken.
# shellcheck shell=bash

# The affinity inject.sh adds to the kube-proxy DaemonSet: no kube-proxy pod
# on node $1.
injected_affinity() {
  printf '{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["%s"]}]}]}}}' "$1"
}

# The DaemonSet's current affinity as JSON ("" if none). Fails if the API fails.
current_affinity() {
  kubectl -n kube-system get daemonset kube-proxy -o jsonpath='{.spec.template.spec.affinity}'
}

# One read of the DaemonSet: its resourceVersion on the first line, then its
# affinity as JSON ("" if none). Fails if the API fails.
read_daemonset() {
  kubectl -n kube-system get daemonset kube-proxy \
    -o jsonpath='{.metadata.resourceVersion}{"\n"}{.spec.template.spec.affinity}'
}

# Ownership record on the control plane: written by inject.sh BEFORE it adds
# the affinity (content: the node), removed by reset.sh once the affinity is
# gone. reset.sh only removes an affinity this lab recorded adding, never an
# identical one somebody else configured.
# shellcheck disable=SC2034  # used by inject.sh and reset.sh
OWNED_FILE="${STATE_DIR}/kube-proxy-broken-affinity"

# JSON Patch that removes the affinity only if it is still exactly the injected
# one for node $1 (the "test" op makes the API reject the whole patch otherwise).
remove_affinity_patch() {
  printf '[{"op":"test","path":"/spec/template/spec/affinity","value":%s},{"op":"remove","path":"/spec/template/spec/affinity"}]' \
    "$(injected_affinity "$1")"
}

# Returns 0 if two JSON documents are equal (key order does not matter).
same_json() {
  python3 -c 'import json, sys; sys.exit(0 if json.loads(sys.argv[1]) == json.loads(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null
}

# "Ready" status of the kube-proxy pod on node $1 ("" if there is none).
# Fails if the API fails.
kube_proxy_ready_on() {
  kubectl -n kube-system get pods -l k8s-app=kube-proxy --field-selector "spec.nodeName=$1" \
    -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}'
}
