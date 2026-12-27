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

# Ownership mark: an annotation on the DaemonSet itself, "<unique id>_g<N>".
# inject.sh adds it IN THE SAME JSON Patch as the affinity, so either both
# exist or neither does: a rejected patch claims nothing, and an interrupted
# inject still leaves proof of what it added.
# The mark alone proves nothing about WHO wrote it, so inject.sh also records it
# in MARK_FILE before the patch, and only a mark equal to that record counts.
# The record alone proves nothing either (the patch may have been rejected).
# <N> is the DaemonSet's metadata.generation right after that patch. The API
# server raises the generation on every spec change, so while it is still <N>
# nobody touched the spec and the affinity is the one inject.sh added. Any later
# spec change (the affinity removed and an identical one added by somebody
# else, but also a "rollout restart") makes ownership uncertain, and an
# uncertain affinity is never removed.
# In a JSON Pointer the "/" of the key is written "~1".
OWNER_KEY="k8s-break-fix-lab/injection"
OWNER_PATH="/metadata/annotations/k8s-break-fix-lab~1injection"
# shellcheck disable=SC2034  # used by inject.sh and reset.sh
MARK_FILE="${STATE_DIR}/kube-proxy-broken-mark"

# The mark of this lab's last injection, from MARK_FILE. Fails if there is no
# record or it does not have exactly the format inject.sh writes: the value
# ends up in JSON and in the drill's command line, so nothing else may pass.
recorded_mark() {
  local mark
  mark="$(cat "$MARK_FILE" 2>/dev/null)" || return 1
  owner_generation "$mark" >/dev/null || return 1
  printf '%s' "$mark"
}

# The current ownership mark ("" if none). Fails if the API fails.
current_owner() {
  kubectl -n kube-system get daemonset kube-proxy -o jsonpath="{.metadata.annotations.${OWNER_KEY}}"
}

# The generation recorded in ownership mark $1. Fails unless the whole mark has
# the format inject.sh writes (digits, T, Z, "-" and "_g" only).
owner_generation() {
  [[ "$1" =~ ^[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9]+_g([0-9]+)$ ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}

# ONE read of the DaemonSet into DS_RV (resourceVersion), DS_GEN (generation),
# DS_OWNER (ownership mark, "" if none) and DS_AFF (affinity as JSON, "" if
# none). Fails if the API fails or the answer lacks resourceVersion/generation.
# shellcheck disable=SC2034  # DS_* are used by inject.sh and reset.sh
read_daemonset() {
  local ds
  ds="$(kubectl -n kube-system get daemonset kube-proxy \
    -o jsonpath="{.metadata.resourceVersion}{\"\\n\"}{.metadata.generation}{\"\\n\"}{.metadata.annotations.${OWNER_KEY}}{\"\\n\"}{.spec.template.spec.affinity}")" || return 1
  DS_RV="" DS_GEN="" DS_OWNER="" DS_AFF=""
  {
    IFS= read -r DS_RV || true
    IFS= read -r DS_GEN || true
    IFS= read -r DS_OWNER || true
    IFS= read -r DS_AFF || true
  } <<<"$ds"
  [[ "$DS_RV" =~ ^[0-9]+$ && "$DS_GEN" =~ ^[0-9]+$ ]]
}

# JSON Patch that adds the affinity for node $1 and the ownership mark $2, only
# if the DaemonSet is still at resourceVersion $3.
add_affinity_patch() {
  printf '[{"op":"test","path":"/metadata/resourceVersion","value":"%s"},{"op":"add","path":"%s","value":"%s"},{"op":"add","path":"/spec/template/spec/affinity","value":%s}]' \
    "$3" "$OWNER_PATH" "$2" "$(injected_affinity "$1")"
}

# JSON Patch that removes the affinity and the ownership mark, only if the mark
# is still $2, the spec has not changed since inject.sh patched it (generation)
# AND the affinity is exactly the injected one for node $1. A failed "test"
# makes the API reject the whole patch. Fails if the mark is malformed.
remove_affinity_patch() {
  local gen
  gen="$(owner_generation "$2")" || return 1
  printf '[{"op":"test","path":"%s","value":"%s"},{"op":"test","path":"/metadata/generation","value":%s},{"op":"test","path":"/spec/template/spec/affinity","value":%s},{"op":"remove","path":"/spec/template/spec/affinity"},{"op":"remove","path":"%s"}]' \
    "$OWNER_PATH" "$2" "$gen" "$(injected_affinity "$1")" "$OWNER_PATH"
}

# JSON Patch that removes only the ownership mark, if it is still $1 (after a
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
