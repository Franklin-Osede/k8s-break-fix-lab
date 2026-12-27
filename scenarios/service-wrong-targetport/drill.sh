#!/usr/bin/env bash
# Scripted walkthrough of the service-wrong-targetport video, run by
# scripts/selftest.sh. Same commands and order as the video (kubectl instead of
# the k alias). In the video the fix is `k edit svc web` in vim; here it is the
# equivalent patch.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check.
# shellcheck disable=SC2329
set -euo pipefail

NODE="${2:-node01}"
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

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
has_ready_endpoints() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  grep -q '^true$' <<<"$o"
}
slice_port_is() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{.items[0].ports[0].port}')" || return 1
  [[ "$o" == "$1" ]]
}
target_port_is() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get svc web -o jsonpath='{.spec.ports[0].targetPort}')" || return 1
  [[ "$o" == "$1" ]]
}
container_port_is() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get deployment web -o jsonpath='{.spec.template.spec.containers[0].ports[0].containerPort}')" || return 1
  [[ "$o" == "$1" ]]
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
  expect_error "the ClusterIP refuses too"

  step D02 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip} | grep title"
  expect_out "Welcome to nginx" "the web pod answers on port 80, so the network works"

  step D03 "The endpoints"
  run "kubectl -n $NS get endpointslices"
  check "the Service HAS ready endpoints (not the Lab 6 problem)" has_ready_endpoints
  check "the EndpointSlice advertises port 8080" slice_port_is 8080

  step D04 "The advertised port"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip}:8080"
  expect_error "port 8080 on the pod refuses"
  expect_out "Connection refused" "nothing listens on 8080"

  step D05 "Service port vs container port"
  run "kubectl -n $NS describe svc web | grep -E 'Port|Endpoints'"
  expect_out "TargetPort: +8080/TCP" "the Service sends traffic to 8080"
  check "the Service targetPort is 8080" target_port_is 8080
  run "kubectl -n $NS describe deployment web | grep -i port"
  expect_out "80/TCP" "the container listens on 80"
  check "the Deployment declares container port 80" container_port_is 80
}

fix() {
  step F01 "Fix the targetPort"
  run "kubectl -n $NS patch svc web --type json -p '[{\"op\":\"test\",\"path\":\"/spec/ports/0/targetPort\",\"value\":8080},{\"op\":\"replace\",\"path\":\"/spec/ports/0/targetPort\",\"value\":80}]'"
  expect_ok "Service patched"
  if fix_failed; then return 0; fi
  run "kubectl -n $NS describe svc web | grep -E 'Port|Endpoints'"
  check "the Service targetPort is 80" target_port_is 80

  step F02 "Verify"
  check_within 30 "the EndpointSlice advertises port 80" slice_port_is 80
  run "kubectl -n $NS get endpointslices"
  run --retry 5 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
}

drill_main "${1:-}"
