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

# Ownership mark: an annotation on the DaemonSet itself, with an id unique to
# each injection. inject.sh adds it IN THE SAME JSON Patch as the affinity, so
# either both exist or neither does: a rejected patch claims nothing, and an
# interrupted inject still leaves proof of what it added. There is no local
# record. It is metadata of the DaemonSet, not of its pod template.
# In a JSON Pointer the "/" of the key is written "~1".
OWNER_KEY="k8s-break-fix-lab/injection"
OWNER_PATH="/metadata/annotations/k8s-break-fix-lab~1injection"

# The current ownership id ("" if none). Fails if the API fails.
current_owner() {
  kubectl -n kube-system get daemonset kube-proxy -o jsonpath="{.metadata.annotations.${OWNER_KEY}}"
}

# ONE read of the DaemonSet into DS_RV (resourceVersion), DS_OWNER (ownership
# id, "" if none) and DS_AFF (affinity as JSON, "" if none). Fails if the API
# fails or the answer has no resourceVersion.
# shellcheck disable=SC2034  # DS_* are used by inject.sh and reset.sh
read_daemonset() {
  local ds
  ds="$(kubectl -n kube-system get daemonset kube-proxy \
    -o jsonpath="{.metadata.resourceVersion}{\"\\n\"}{.metadata.annotations.${OWNER_KEY}}{\"\\n\"}{.spec.template.spec.affinity}")" || return 1
  DS_RV="" DS_OWNER="" DS_AFF=""
  {
    IFS= read -r DS_RV || true
    IFS= read -r DS_OWNER || true
    IFS= read -r DS_AFF || true
  } <<<"$ds"
  [[ "$DS_RV" =~ ^[0-9]+$ ]]
}

# JSON Patch that adds the affinity for node $1 and the ownership id $2, only
# if the DaemonSet is still at resourceVersion $3.
add_affinity_patch() {
  printf '[{"op":"test","path":"/metadata/resourceVersion","value":"%s"},{"op":"add","path":"%s","value":"%s"},{"op":"add","path":"/spec/template/spec/affinity","value":%s}]' \
    "$3" "$OWNER_PATH" "$2" "$(injected_affinity "$1")"
}

# JSON Patch that removes the affinity and the ownership id, only if the id is
# still $2 AND the affinity is still exactly the injected one for node $1 (a
# failed "test" makes the API reject the whole patch).
remove_affinity_patch() {
  printf '[{"op":"test","path":"%s","value":"%s"},{"op":"test","path":"/spec/template/spec/affinity","value":%s},{"op":"remove","path":"/spec/template/spec/affinity"},{"op":"remove","path":"%s"}]' \
    "$OWNER_PATH" "$2" "$(injected_affinity "$1")" "$OWNER_PATH"
}

# JSON Patch that removes only the ownership id, if it is still $1 (after a
# manual fix that removed just the affinity).
remove_owner_patch() {
  printf '[{"op":"test","path":"%s","value":"%s"},{"op":"remove","path":"%s"}]' "$OWNER_PATH" "$1" "$OWNER_PATH"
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
