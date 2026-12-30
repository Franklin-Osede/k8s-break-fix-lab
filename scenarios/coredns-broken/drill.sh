#!/usr/bin/env bash
# Scripted walkthrough of the coredns-broken video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias). In the
# video the fix is `k -n kube-system edit cm coredns` in vim; here it is the
# equivalent patch, followed by the same CoreDNS restart.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check.
# shellcheck disable=SC2329
set -euo pipefail

NODE="${2:-node01}"
NS="break-fix-app"
FQDN="web.${NS}.svc.cluster.local"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"
# shellcheck source=SCRIPTDIR/lib-coredns.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-coredns.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when kubectl fails (see out_or_fail).
all_nodes_ready() {
  local o
  o="$(out_or_fail kubectl get nodes -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}')" || return 1
  [[ -n "$o" ]] && ! grep -vqx True <<<"$o"
}
pod_on() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pod "$1" -o jsonpath='{.spec.nodeName} {.status.phase}')" || return 1
  [[ "$o" == "$2 Running" ]]
}
web_pod_running_elsewhere() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].spec.nodeName} {.items[0].status.phase}')" || return 1
  [[ "${o#* }" == Running && "${o%% *}" != "$NODE" && -n "${o%% *}" ]]
}
coredns_pods_not_ready() {
  local o
  o="$(out_or_fail kubectl -n kube-system get pods -l k8s-app=kube-dns -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}')" || return 1
  [[ -n "$o" ]] && ! grep -qx True <<<"$o"
}
kube_dns_no_ready_endpoints() {
  local o
  o="$(out_or_fail kubectl -n kube-system get endpointslices -l kubernetes.io/service-name=kube-dns -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  ! grep -q '^true$' <<<"$o"
}
corefile() { out_or_fail kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}'; }
corefile_has_original_zone() {
  local o
  o="$(corefile)" || return 1
  grep -q 'kubernetes cluster\.local ' <<<"$o" && ! grep -q 'kubernets ' <<<"$o"
}
coredns_available() {
  local o
  o="$(out_or_fail kubectl -n kube-system get deployment coredns -o jsonpath='{.status.availableReplicas}')" || return 1
  [[ "${o:-0}" -gt 0 ]]
}
namespace_gone() {
  local o
  o="$(out_or_fail kubectl get namespace "$NS" --ignore-not-found -o name)" || return 1
  [[ -z "$o" ]]
}
no_records() { [[ ! -e "${STATE_DIR}/coredns-broken/injected.sha256" && ! -e "${STATE_DIR}/coredns-broken/Corefile.orig" ]]; }

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "all nodes are Ready" all_nodes_ready

  step S02 "The app"
  run "kubectl -n $NS get pods -o wide"
  check "client runs on ${NODE}" pod_on client "$NODE"
  check "web runs on another node" web_pod_running_elsewhere

  step S03 "The symptom"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 web"
  expect_error "client cannot reach http://web"
  expect_out "bad address" "the name does not resolve"
}

diagnose() {
  local cluster_ip web_ip
  cluster_ip="$(kubectl -n "$NS" get svc web -o jsonpath='{.spec.clusterIP}')"
  web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"

  step D01 "The Service IP"
  run "kubectl -n $NS get svc web"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${cluster_ip} | grep title"
  expect_out "Welcome to nginx" "the ClusterIP answers, so the Service and kube-proxy work"

  step D02 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip} | grep title"
  expect_out "Welcome to nginx" "the pod answers across nodes, so the pod network works"

  step D03 "Ask DNS directly"
  run "kubectl -n $NS exec client -- nslookup ${FQDN}"
  expect_error "the full Service name does not resolve"

  step D04 "CoreDNS itself"
  run "kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide"
  check "the CoreDNS pods are not Ready" coredns_pods_not_ready
  # describe shows each address with its Ready condition; the plain list shows
  # the pod IPs even when they are not ready.
  run "kubectl -n kube-system describe endpointslices -l kubernetes.io/service-name=kube-dns | grep -E 'Addresses|Ready'"
  expect_out "Ready: +false" "the kube-dns endpoints are not ready"
  check "the kube-dns Service has no ready endpoints" kube_dns_no_ready_endpoints

  step D05 "The CoreDNS logs"
  run --retry 10 "kubectl -n kube-system logs deployment/coredns --tail=5 | grep -i kubernets"
  expect_out "kubernets" "the logs name the unknown directive"

  step D06 "The CoreDNS configuration"
  run "kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}'"
  expect_out "kubernets cluster\.local " "the Corefile says kubernets instead of kubernetes"
}

fix() {
  local fixed patch cluster_ip
  cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')"
  step F01 "Fix the typo"
  # Build the patch in files, so the transcript shows a short command.
  fixed="${RUN_DIR}/Corefile.fixed"
  patch="${RUN_DIR}/coredns-fix.json"
  # read_corefile keeps it byte for byte ($(...) would drop the final newline).
  # The patch tests the resourceVersion of that read, so a change somebody made
  # in between is never overwritten: the API rejects the patch instead.
  if ! read_corefile "${fixed}.live"; then
    fail "the CoreDNS ConfigMap can be read"
    return 0
  fi
  sed 's/kubernets cluster\.local /kubernetes cluster.local /' "${fixed}.live" >"$fixed"
  if cmp -s "${fixed}.live" "$fixed"; then
    fail "the injected typo is still in the Corefile"
    return 0
  fi
  corefile_patch "$fixed" "$CF_RV" >"$patch"
  run "kubectl -n kube-system patch configmap coredns --type json --patch-file ${patch}"
  expect_ok "ConfigMap patched"
  if fix_failed; then return 0; fi
  check "the Corefile says kubernetes again" corefile_has_original_zone

  step F02 "Restart CoreDNS"
  run "kubectl -n kube-system rollout restart deployment coredns"
  expect_ok "restart requested"
  run "kubectl -n kube-system rollout status deployment coredns --timeout=120s"
  expect_ok "CoreDNS rolled out"

  step F03 "Verify"
  run --retry 10 "kubectl -n $NS exec client -- nslookup ${FQDN}"
  expect_out "^Address:[[:space:]]+${cluster_ip//./\\.}\$" "the full Service name resolves to the ClusterIP"
  run --retry 5 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
  check "the Corefile is the original (kubernetes cluster.local)" corefile_has_original_zone
  check "CoreDNS has an available replica" coredns_available
  check "no injection records left on the control plane" no_records
}

drill_main "${1:-}"
