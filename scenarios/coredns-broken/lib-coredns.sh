# Shared by inject.sh, reset.sh and drill.sh of coredns-broken.
# shellcheck shell=bash

# ONE read of the CoreDNS ConfigMap: the Corefile goes to file $1, byte for
# byte, and its resourceVersion to CF_RV. Fails if the API fails.
read_corefile() {
  local raw="$1.raw"
  CF_RV=""
  kubectl -n kube-system get configmap coredns \
    -o jsonpath='{.metadata.resourceVersion}{"\n"}{.data.Corefile}' >"$raw" || { rm -f "$raw"; return 1; }
  IFS= read -r CF_RV <"$raw" || true
  tail -n +2 "$raw" >"$1"
  rm -f "$raw"
  [[ "$CF_RV" =~ ^[0-9]+$ && -s "$1" ]]
}

file_sha() { sha256sum <"$1" | awk '{print $1}'; }

# Prints a JSON Patch that replaces the Corefile with file $1, only if the
# ConfigMap is still at resourceVersion $2: a change made since it was read
# makes the API reject the patch instead of being overwritten.
corefile_patch() {
  python3 -c 'import json, sys
print(json.dumps([
    {"op": "test", "path": "/metadata/resourceVersion", "value": sys.argv[2]},
    {"op": "replace", "path": "/data/Corefile", "value": open(sys.argv[1], newline="").read()},
]))' "$1" "$2"
}

write_corefile() {
  local patch
  patch="$(corefile_patch "$1" "$2")" || return 1
  kubectl -n kube-system patch configmap coredns --type json -p "$patch" >/dev/null
}
