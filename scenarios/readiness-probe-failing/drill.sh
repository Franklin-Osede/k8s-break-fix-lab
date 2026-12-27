#!/usr/bin/env bash
# Scripted walkthrough of the readiness-probe-failing video, run by
# scripts/selftest.sh. Same commands and order as the video (kubectl instead of
# the k alias). In the video the fix is `k edit deployment web` in vim; here it
# is the equivalent patch.
# Wording checked on the real cluster (2026-12-23, run
# readiness-probe-failing-20261223T081955Z, kubelet v1.37.2, busybox 1.36):
#   wget web        wget: can't connect to remote host (<ClusterIP>): Connection refused
#   probe events    Readiness probe failed: Get "http://<ip>:80/healthz": ... connection refused
#                   (while nginx starts), then
#                   Readiness probe failed: HTTP probe failed with statuscode: 404
#   wget /healthz   wget: server returned error: HTTP/1.1 404 Not Found
# The table of "get endpointslices" lists the pod IP whether it is ready or
# not, so D02 also shows the Ready condition with describe.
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
# The web pod runs on another node, but is not Ready.
web_running_not_ready() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pods -l app=web \
    -o jsonpath='{.items[0].spec.nodeName} {.items[0].status.phase} {.items[0].status.conditions[?(@.type=="Ready")].status}')" || return 1
  read -r node phase ready <<<"$o"
  [[ -n "$node" && "$node" != "$NODE" && "$phase" == Running && "$ready" == False ]]
}
# The EndpointSlice lists the pod, and none of its endpoints is ready.
endpoint_listed_not_ready() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  grep -q '^false$' <<<"$o" && ! grep -q '^true$' <<<"$o"
}
has_ready_endpoints() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  grep -q '^true$' <<<"$o"
}
probe_path_is() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get deployment web \
    -o jsonpath='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}')" || return 1
  [[ "$o" == "$1" ]]
}
probe_404_reported() {
  local o
  o="$(out_or_fail kubectl -n "$NS" describe pod -l app=web)" || return 1
  grep -q 'HTTP probe failed with statuscode: 404' <<<"$o"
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
  check "web runs on another node, but is not Ready" web_running_not_ready

  step S03 "The symptom"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 web"
  expect_error "client cannot reach http://web"
  # The ClusterIP, not 127.0.0.1 (a DNS answer, see inject.sh).
  expect_out "\\(${cluster_ip//./\\.}\\): Connection refused" "the ClusterIP ${cluster_ip} refuses the connection"
}

diagnose() {
  local web_ip
  web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"
  save_var WEB_IP "$web_ip"

  step D01 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip} | grep title"
  expect_out "Welcome to nginx" "the web pod answers on port 80, so the app and the network work"

  step D02 "The endpoints"
  run "kubectl -n $NS get endpointslices -o wide"
  check "the pod is in the EndpointSlice, but not ready (not the Lab 6 problem)" endpoint_listed_not_ready
  # UNVERIFIED until the next real self-test: the describe format of the Ready condition.
  run "kubectl -n $NS describe endpointslice -l kubernetes.io/service-name=web | grep -i ready"
  expect_out "Ready: +false" "describe shows the endpoint as Ready: false"

  step D03 "Why the pod is not Ready"
  # The first probe can hit nginx while it starts; the 404 comes one period later.
  check_within 30 "the kubelet has reported the 404" probe_404_reported
  run "kubectl -n $NS describe pod -l app=web | grep -i readiness"
  expect_out "/healthz" "the readiness probe asks for /healthz"
  expect_out "Readiness probe failed: HTTP probe failed with statuscode: 404" "the kubelet reports: HTTP probe failed with statuscode 404"
  check "the Deployment's probe path is /healthz" probe_path_is /healthz

  step D04 "The probe path on the pod"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip}/healthz"
  expect_error "nginx does not serve /healthz"
  expect_out "404" "nginx answers 404 Not Found"
}

fix() {
  step F01 "Fix the probe path"
  run "kubectl -n $NS patch deployment web --type json -p '[{\"op\":\"test\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"/healthz\"},{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"/\"}]'"
  expect_ok "Deployment patched"
  if fix_failed; then return 0; fi
  check "the probe path is /" probe_path_is /

  step F02 "The new pod becomes Ready"
  run "kubectl -n $NS rollout status deployment/web --timeout=90s"
  expect_ok "the rollout finished"
  run "kubectl -n $NS get pods -o wide"
  check_within 30 "the Service has a ready endpoint" has_ready_endpoints

  step F03 "Verify"
  run --retry 5 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
}

drill_main "${1:-}"
