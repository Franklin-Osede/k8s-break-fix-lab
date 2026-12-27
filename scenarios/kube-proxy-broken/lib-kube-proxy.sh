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
