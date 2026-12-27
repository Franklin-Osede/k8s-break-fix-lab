#!/usr/bin/env bash
# Scripted walkthrough of the service-no-endpoints video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias). In the
# video the fix is `k edit svc web` in vim; here it is the equivalent patch.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check; upper-case values
# come from load_vars.
# shellcheck disable=SC2329,SC2153
set -euo pipefail

NODE="${2:-node01}"
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when kubectl fails, so an unreachable API is a FAIL,
# never an empty "nothing found" PASS (see out_or_fail).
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
# Prints the number of ready endpoints; returns 1 if the API does not answer.
ready_endpoints() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  grep -c '^true$' <<<"$o" || true
}
no_ready_endpoints() {
  local n
  n="$(ready_endpoints)" || return 1
  [[ "$n" -eq 0 ]]
}
has_ready_endpoints() {
  local n
  n="$(ready_endpoints)" || return 1
  [[ "$n" -gt 0 ]]
}
selector_is() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get svc web -o jsonpath='{.spec.selector}')" || return 1
  [[ "$o" == "$1" ]]
}
web_pod_label_is_web() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pods -l app=web -o name)" || return 1
  [[ -n "$o" ]]
}
namespace_gone() {
  local o
  o="$(out_or_fail kubectl get namespace "$NS" --ignore-not-found -o name)" || return 1
  [[ -z "$o" ]]
}

# --- phases ---------------------------------------------------------------------
symptom() {
  local cluster_ip
  cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')"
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
  # The ClusterIP, not 127.0.0.1 (a DNS answer, see service_resolves_everywhere).
  expect_out "\\(${cluster_ip//./\\.}\\): Connection refused" "the ClusterIP ${cluster_ip} refuses the connection"
}

diagnose() {
  local cluster_ip web_ip
  cluster_ip="$(kubectl -n "$NS" get svc web -o jsonpath='{.spec.clusterIP}')"
  web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"

  step D01 "The Service IP"
  run "kubectl -n $NS get svc web"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${cluster_ip}"
  expect_error "the ClusterIP does not answer"

  step D02 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip} | grep title"
  expect_out "Welcome to nginx" "the web pod answers by IP, so the pod network works"

  step D03 "The endpoints"
  run "kubectl -n $NS get endpointslices"
  check "the web Service has no ready endpoints" no_ready_endpoints

  step D04 "The selector"
  run "kubectl -n $NS get svc web -o wide"
  check "the Service selects app=webapp" selector_is '{"app":"webapp"}'
  run "kubectl -n $NS get pods --show-labels"
  check "the web pod is labelled app=web" web_pod_label_is_web
}

fix() {
  step F01 "Fix the selector"
  run "kubectl -n $NS patch svc web --type json -p '[{\"op\":\"test\",\"path\":\"/spec/selector\",\"value\":{\"app\":\"webapp\"}},{\"op\":\"replace\",\"path\":\"/spec/selector\",\"value\":{\"app\":\"web\"}}]'"
  expect_ok "Service patched"
  if fix_failed; then return 0; fi
  run "kubectl -n $NS get svc web -o wide"
  check "the Service selects app=web" selector_is '{"app":"web"}'

  step F02 "Verify"
  check_within 30 "the web Service has a ready endpoint" has_ready_endpoints
  run "kubectl -n $NS get endpointslices"
  run --retry 5 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
}

drill_main "${1:-}"
