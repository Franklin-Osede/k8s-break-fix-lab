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
all_nodes_ready() {
  ! kubectl get nodes -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' | grep -vqx True
}
pod_on() { [[ "$(kubectl -n "$NS" get pod "$1" -o jsonpath='{.spec.nodeName} {.status.phase}')" == "$2 Running" ]]; }
web_pod_running_elsewhere() {
  local n
  n="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].spec.nodeName} {.items[0].status.phase}')"
  [[ "${n#* }" == Running && "${n%% *}" != "$NODE" ]]
}
ready_endpoints() {
  kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' | grep -c '^true$' || true
}
no_ready_endpoints() { [[ "$(ready_endpoints)" -eq 0 ]]; }
has_ready_endpoints() { [[ "$(ready_endpoints)" -gt 0 ]]; }
selector_is() { [[ "$(kubectl -n "$NS" get svc web -o jsonpath='{.spec.selector}')" == "$1" ]]; }
web_pod_label_is_web() { [[ "$(kubectl -n "$NS" get pods -l app=web -o name | wc -l)" -ge 1 ]]; }
namespace_gone() { ! kubectl get namespace "$NS" >/dev/null 2>&1; }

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
  run "kubectl -n $NS patch svc web -p '{\"spec\":{\"selector\":{\"app\":\"web\"}}}'"
  expect_ok "Service patched"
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
