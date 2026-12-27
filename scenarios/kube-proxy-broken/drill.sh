#!/usr/bin/env bash
# Scripted walkthrough of the kube-proxy-broken video, run by
# scripts/selftest.sh. Same commands and order as the video (kubectl instead of
# the k alias). In the video the fix is `k -n kube-system edit ds kube-proxy`
# (delete the affinity block); here it is the equivalent patch.
# Checked on the real cluster (2026-12-27): kube-proxy runs as a DaemonSet, one
# pod per node, mode iptables ("Using iptables Proxier"), Service rules in the
# nat table chain KUBE-SERVICES with comments like "<ns>/<svc>... cluster IP".
# Checked on the real cluster (2026-12-27, run kube-proxy-broken-20261227T094129Z
# and manual captures): the DaemonSet controller removes the pod from the
# excluded node (DESIRED 2); node01 keeps its old rules (kube-dns, kubernetes)
# but has none for break-fix-app/web; wget to the ClusterIP and to "web" gives
# "wget: download timed out". Trap: the upstream DNS answers the bare name
# "web." with 127.0.0.1, so right after the Service is created "web" can
# resolve to 127.0.0.1 ("can't connect to remote host (127.0.0.1): Connection
# refused"); inject.sh waits that out, and S03 requires the timeout.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check; upper-case values
# come from load_vars.
# shellcheck disable=SC2329,SC2153
set -euo pipefail

NODE="${2:-node01}"
NS="break-fix-app"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "${DIR}/../../scripts/test/drill-lib.sh"
# shellcheck source=SCRIPTDIR/lib-kube-proxy.sh
source "${DIR}/lib-kube-proxy.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when kubectl fails (see out_or_fail).
all_nodes_ready() {
  local o
  o="$(out_or_fail kubectl get nodes -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}')" || return 1
  [[ -n "$o" ]] && ! grep -vqx True <<<"$o"
}
client_ready_on_node() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pod client -o jsonpath='{.spec.nodeName} {.status.conditions[?(@.type=="Ready")].status}')" || return 1
  [[ "$o" == "$NODE True" ]]
}
web_ready_elsewhere() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].spec.nodeName} {.items[0].status.conditions[?(@.type=="Ready")].status}')" || return 1
  read -r node ready <<<"$o"
  [[ -n "$node" && "$node" != "$NODE" && "$ready" == True ]]
}
has_ready_endpoints() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}')" || return 1
  grep -q '^true$' <<<"$o"
}
# The EndpointSlice of web has port 80 and the web pod's IP as a ready
# endpoint, so selector, port and readiness are all fine (Labs 6, 8, 9 ruled out).
endpoint_is_web_pod_on_80() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*]}{range .ports[*]}{.port}{" "}{end}|{range .endpoints[*]}{.addresses[0]}={.conditions.ready}{" "}{end}{"\n"}{end}')" || return 1
  local line ports endpoints
  while IFS= read -r line; do
    [[ "$line" == *"|"* ]] || continue
    ports=" ${line%%|*} "
    endpoints=" ${line#*|} "
    [[ "$ports" == *" 80 "* && "$endpoints" == *" ${WEB_IP}=true "* ]] && return 0
  done <<<"$o"
  return 1
}
no_kube_proxy_on_node() {
  local o
  o="$(out_or_fail kube_proxy_ready_on "$NODE")" || return 1
  [[ -z "$o" ]]
}
kube_proxy_ready_on_node() {
  local o
  o="$(out_or_fail kube_proxy_ready_on "$NODE")" || return 1
  [[ "$o" == True ]]
}
ds_misses_a_node() {
  local desired nodes
  desired="$(out_or_fail kubectl -n kube-system get daemonset kube-proxy -o jsonpath='{.status.desiredNumberScheduled}')" || return 1
  nodes="$(out_or_fail kubectl get nodes -o name)" || return 1
  [[ -n "$desired" ]] && ((desired < $(grep -c . <<<"$nodes")))
}
ds_on_every_node() {
  local s nodes total
  s="$(out_or_fail kubectl -n kube-system get daemonset kube-proxy \
    -o jsonpath='{.status.desiredNumberScheduled}/{.status.numberReady}/{.status.updatedNumberScheduled}')" || return 1
  nodes="$(out_or_fail kubectl get nodes -o name)" || return 1
  total="$(grep -c . <<<"$nodes")"
  [[ "$s" == "${total}/${total}/${total}" ]]
}
affinity_is_injected() {
  local o
  o="$(out_or_fail current_affinity)" || return 1
  [[ -n "$o" ]] && same_json "$o" "$(injected_affinity "$NODE")"
}
mark_is() {
  local o
  o="$(out_or_fail current_owner)" || return 1
  [[ "$o" == "$1" ]]
}
no_ownership_mark() {
  local o
  o="$(out_or_fail current_owner)" || return 1
  [[ -z "$o" ]]
}
no_affinity() {
  local o
  o="$(out_or_fail current_affinity)" || return 1
  [[ -z "$o" ]]
}
# The nat chain KUBE-SERVICES of node $1 was read (the chain is listed) and
# does / does not have a rule for Service web. A failed read is never "no rule".
web_rule_on() { # <node> <yes|no>
  local o
  o="$(out_or_fail lab_on_node "$1" "sudo -n iptables -t nat -S KUBE-SERVICES")" || return 1
  grep -q '^-N KUBE-SERVICES$' <<<"$o" || return 1
  if [[ "$2" == yes ]]; then grep -q -- "${NS}/web" <<<"$o"; else ! grep -q -- "${NS}/web" <<<"$o"; fi
}
namespace_gone() {
  local o
  o="$(out_or_fail kubectl get namespace "$NS" --ignore-not-found -o name)" || return 1
  [[ -z "$o" ]]
}

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "all nodes are Ready" all_nodes_ready

  step S02 "The app"
  run "kubectl -n $NS get pods -o wide"
  check "client runs and is Ready on ${NODE}" client_ready_on_node
  check "web runs and is Ready on another node" web_ready_elsewhere

  step S03 "The symptom"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 web"
  expect_error "client cannot reach http://web"
  expect_out "wget: download timed out" "the request times out"
}

diagnose() {
  local web_ip other cluster_ip
  web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"
  other="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].spec.nodeName}')"
  cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}')"
  save_var WEB_IP "$web_ip"
  save_var OTHER "$other"
  save_var CLUSTER_IP "$cluster_ip"
  WEB_IP="$web_ip"

  step D00 "The name and the Service IP"
  run "kubectl -n $NS exec client -- nslookup web.${NS}.svc.cluster.local"
  expect_out "Address:[[:space:]]+${cluster_ip//./\\.}\$" "the name resolves to the ClusterIP ${cluster_ip}, so DNS works"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${cluster_ip}"
  expect_error "the ClusterIP does not answer"
  expect_out "wget: download timed out" "the ClusterIP times out"

  step D01 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip} | grep title"
  expect_out "Welcome to nginx" "the web pod answers directly, so the app and the pod network work"

  step D02 "The endpoints"
  run "kubectl -n $NS get endpointslices -o wide"
  check "the endpoint is the web pod (${web_ip}), ready, on port 80 (selector, port and readiness are fine)" endpoint_is_web_pod_on_80

  step D03 "Who turns Services into rules"
  run "kubectl -n kube-system get pods -l k8s-app=kube-proxy -o wide"
  check "there is no kube-proxy pod on ${NODE}" no_kube_proxy_on_node

  step D04 "The DaemonSet"
  run "kubectl -n kube-system get daemonset kube-proxy"
  check "the kube-proxy DaemonSet schedules fewer pods than there are nodes" ds_misses_a_node
  run "kubectl -n kube-system get daemonset kube-proxy -o jsonpath='{.spec.template.spec.affinity}'; echo"
  expect_out "NotIn" "an affinity keeps kube-proxy off some nodes"
  check "the affinity excludes ${NODE}" affinity_is_injected

  step D05 "The rules on the nodes"
  run --on "$NODE" "sudo iptables -t nat -S KUBE-SERVICES | grep ${NS}/web"
  check "${NODE}'s KUBE-SERVICES chain has no rule for Service web" web_rule_on "$NODE" no
  run --on "$other" "sudo iptables -t nat -S KUBE-SERVICES | grep ${NS}/web"
  expect_out "${NS}/web" "${other} has the rule for Service web"
  check "${other}'s KUBE-SERVICES chain has the rule for Service web" web_rule_on "$other" yes
}

fix() {
  local mark patch
  step F01 "Remove the affinity"
  # The command line only ever gets the mark this lab recorded, with its format
  # checked, never the text of the cluster's annotation (run uses bash -c).
  if ! mark="$(recorded_mark)" || ! patch="$(remove_affinity_patch "$NODE" "$mark")"; then
    fail "this lab has a valid record of its ownership mark"
    return 0
  fi
  check "the DaemonSet carries the ownership mark this lab recorded" mark_is "$mark"
  run "kubectl -n kube-system patch daemonset kube-proxy --type json -p '${patch}'"
  expect_ok "DaemonSet patched"
  # Without the fix, waiting for kube-proxy and the app proves nothing.
  if fix_failed; then return 0; fi
  check "the kube-proxy DaemonSet has no affinity" no_affinity

  step F02 "kube-proxy comes back"
  run "kubectl -n kube-system rollout status daemonset/kube-proxy --timeout=180s"
  expect_ok "the rollout finished"
  check_within 90 "kube-proxy is Ready on ${NODE}" kube_proxy_ready_on_node
  run "kubectl -n kube-system get pods -l k8s-app=kube-proxy -o wide"

  step F03 "Verify"
  run --retry 10 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check "the kube-proxy DaemonSet has no affinity" no_affinity
  check "the kube-proxy DaemonSet has no ownership mark of this lab" no_ownership_mark
  check_within 120 "kube-proxy runs and is ready on every node" ds_on_every_node
  check "kube-proxy is Ready on ${NODE}" kube_proxy_ready_on_node
  check_within 120 "namespace ${NS} is gone" namespace_gone
}

drill_main "${1:-}"
