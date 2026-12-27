#!/usr/bin/env bash
# Scripted walkthrough of the cni-cross-node video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias); the
# silent checks prove that each step shows the evidence the narration relies on.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check; WEB_IP and other
# upper-case values come from load_vars.
# shellcheck disable=SC2329,SC2153
set -euo pipefail

NODE="${2:-node01}"
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when kubectl or ssh fails, so an unreachable API or node
# is a FAIL, never an empty "nothing found" PASS (see out_or_fail).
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
flannel_all_running() {
  local o
  o="$(out_or_fail kubectl -n kube-flannel get pods -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}')" || return 1
  [[ -n "$o" ]] && ! grep -vqx Running <<<"$o"
}
# Prints "<port> <mark>" recorded by inject.sh on the node. Its whole format is
# checked, because F01 puts both values in a command line.
injected_rule() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n cat /var/lib/k8s-break-fix/cni-cross-node/record")" || return 1
  [[ "$o" =~ ^[0-9]+\ node-hardening-[0-9A-Z-]+$ ]] || return 1
  printf '%s' "$o"
}
rule1_is_injected() {
  local o rec
  rec="$(injected_rule)" || return 1
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n iptables -L INPUT -n --line-numbers")" || return 1
  o="$(awk '$1 == 1' <<<"$o")"
  [[ "$o " == *"dpt:${VXLAN_PORT} "* && "$o" == *"${rec#* }"* ]]
}
rule1_pkts() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n iptables -vnxL INPUT --line-numbers")" || return 1
  awk '$1 == 1 {print $2}' <<<"$o"
}
counter_went_up() {
  local now
  now="$(rule1_pkts)" || return 1
  [[ "$now" =~ ^[0-9]+$ && "$now" -gt "${PKTS_BEFORE:-0}" ]]
}
no_injected_rule() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n iptables -S INPUT")" || return 1
  [[ -n "$o" ]] && ! grep -q 'node-hardening' <<<"$o"
}
no_record_on_node() {
  local o
  # The whole test runs under sudo: if sudo fails, nothing is printed and the
  # check fails, instead of falling into the "absent" branch.
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n sh -c 'if [ -e /var/lib/k8s-break-fix/cni-cross-node/record ] || [ -e /var/lib/k8s-break-fix/cni-cross-node/port ]; then echo present; else echo absent; fi'")" || return 1
  [[ "$o" == absent ]]
}
namespace_gone() {
  local o
  o="$(out_or_fail kubectl get namespace "$NS" --ignore-not-found -o name)" || return 1
  [[ -z "$o" ]]
}
no_probe_pods() {
  local o
  o="$(out_or_fail kubectl -n default get pods -l k8s-break-fix-lab/probe -o name)" || return 1
  [[ -z "$o" ]]
}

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
  local cluster_ip web_ip local_ip port
  cluster_ip="$(kubectl -n "$NS" get svc web -o jsonpath='{.spec.clusterIP}')"
  web_ip="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].status.podIP}')"

  step D01 "The Service IP"
  run "kubectl -n $NS get svc web"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${cluster_ip}"
  expect_error "the ClusterIP does not answer"
  expect_out "timed out" "it is a timeout, not a refusal"

  step D02 "The pod IP"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${web_ip}"
  expect_error "the web pod IP does not answer"
  expect_out "timed out" "it is a timeout"

  step D03 "Same node"
  run "kubectl -n $NS run local --image=nginx:1.27-alpine --overrides='{\"apiVersion\":\"v1\",\"spec\":{\"nodeName\":\"${NODE}\"}}'"
  expect_ok "local pod created"
  kubectl -n "$NS" wait pod local --for=condition=Ready --timeout=120s >/dev/null 2>&1 || true
  run "kubectl -n $NS get pod local -o wide"
  check "local runs on ${NODE}" pod_on local "$NODE"
  local_ip="$(kubectl -n "$NS" get pod local -o jsonpath='{.status.podIP}')"
  run "kubectl -n $NS exec client -- wget -qO- -T 3 ${local_ip} | grep title"
  expect_out "Welcome to nginx" "the pod on the same node answers"

  step D04 "Flannel"
  run "kubectl -n kube-flannel get pods -o wide"
  check "all Flannel pods are Running" flannel_all_running

  step D05 "The overlay"
  run --on "$NODE" "ip -d link show flannel.1"
  expect_out "dstport [0-9]+" "flannel.1 is a VXLAN device with a destination port"
  port="$(grep -o 'dstport [0-9]*' <<<"$LAST_OUT" | awk '{print $2}' || true)"
  save_var VXLAN_PORT "$port"
  VXLAN_PORT="$port"

  step D06 "The firewall"
  run --on "$NODE" "sudo iptables -vnL INPUT --line-numbers | head -4"
  check "rule 1 drops UDP ${VXLAN_PORT}" rule1_is_injected
  PKTS_BEFORE="$(rule1_pkts)"
  save_var PKTS_BEFORE "$PKTS_BEFORE"
  run --on "$NODE" "curl -s -m 3 http://${web_ip}"
  expect_error "the request from ${NODE} to the web pod times out"
  run --on "$NODE" "sudo iptables -vnL INPUT --line-numbers | head -4"
  check "the DROP counter went up (was ${PKTS_BEFORE}); supporting evidence only, background VXLAN traffic also counts" counter_went_up
  save_var WEB_IP "$web_ip"
}

fix() {
  step F01 "Delete the rule"
  # The video deletes it by number (sudo iptables -D INPUT 1). Here it is
  # deleted by its exact content, so a rule inserted meanwhile is never hit.
  local rec
  if ! rec="$(injected_rule)"; then
    fail "the injection record on ${NODE} is valid"
    return 0
  fi
  check "rule 1 is still the injected rule" rule1_is_injected
  if fix_failed; then return 0; fi
  run --on "$NODE" "sudo iptables -D INPUT -p udp --dport ${rec%% *} -m comment --comment ${rec#* } -j DROP"
  expect_ok "rule deleted"
  if fix_failed; then return 0; fi
  run --on "$NODE" "sudo iptables -vnL INPUT --line-numbers | head -4"
  expect_no_out "${rec#* }" "the injected rule is gone"
  run --on "$NODE" --retry 3 "curl -s -m 3 http://${WEB_IP} | grep title"
  expect_out "Welcome to nginx" "${NODE} reaches the web pod once the rule is gone (this proves the rule was the cause)"

  step F02 "Verify from the pod"
  run --retry 3 "kubectl -n $NS exec client -- wget -qO- -T 3 ${WEB_IP} | grep title"
  expect_out "Welcome to nginx" "client reaches the web pod by IP"
  run --retry 3 "kubectl -n $NS exec client -- wget -qO- -T 3 web | grep title"
  expect_out "Welcome to nginx" "client reaches http://web by name"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
  check "no injected firewall rule on ${NODE}" no_injected_rule
  check "no injection record on ${NODE}" no_record_on_node
  check_within 60 "no verify probe pods left" no_probe_pods
}

drill_main "${1:-}"
