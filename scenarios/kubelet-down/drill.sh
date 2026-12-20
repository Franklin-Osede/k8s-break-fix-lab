#!/usr/bin/env bash
# Scripted walkthrough of the kubelet-down video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias).
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check.
# shellcheck disable=SC2329
set -euo pipefail

NODE="${2:-node01}"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when kubectl or ssh fails (see out_or_fail).
node_ready_is() {
  local o
  o="$(out_or_fail kubectl get node "$NODE" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" || return 1
  [[ "$o" == "$1" ]]
}
node_not_ready() {
  local o
  o="$(out_or_fail kubectl get node "$NODE" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" || return 1
  [[ -n "$o" && "$o" != True ]]
}
kubelet_state_is() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" 'systemctl is-active kubelet || true')" || return 1
  [[ "$o" == "$1" ]]
}
kubelet_enabled() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" 'systemctl is-enabled kubelet || true')" || return 1
  [[ "$o" == enabled ]]
}

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "${NODE} is NotReady" node_not_ready
}

diagnose() {
  step D01 "What the control plane says"
  run "kubectl describe node ${NODE} | grep -A8 Conditions:"
  expect_out "stopped posting node status" "the kubelet stopped posting node status"

  step D02 "The kubelet service"
  run --on "$NODE" "systemctl status kubelet --no-pager | head -5"
  expect_out "inactive \(dead\)" "the kubelet is inactive (dead)"
  check "the kubelet is still enabled (stopped, not disabled)" kubelet_enabled

  step D03 "The kubelet journal"
  run --on "$NODE" "sudo journalctl -u kubelet --no-pager -n 5"
  expect_out "Stopped kubelet" "the journal shows a clean stop, not a crash"
}

fix() {
  step F01 "Start the kubelet"
  run --on "$NODE" "sudo systemctl start kubelet"
  expect_ok "kubelet started"
  run --on "$NODE" --retry 5 "systemctl is-active kubelet"
  expect_out "^active$" "the kubelet is active"

  step F02 "The node comes back"
  check_within 90 "${NODE} is Ready again" node_ready_is True
  run "kubectl get nodes"
}

clean() {
  step C01 "Clean environment"
  check "the kubelet is active on ${NODE}" kubelet_state_is active
  check "the kubelet is enabled on ${NODE} (unchanged)" kubelet_enabled
  check_within 90 "${NODE} is Ready" node_ready_is True
}

drill_main "${1:-}"
