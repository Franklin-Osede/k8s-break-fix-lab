#!/usr/bin/env bash
# Scripted walkthrough of the containerd-down video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias).
# Wording checked on the real cluster (2026-12-22, node01, kubelet v1.37.2,
# containerd 2.2.1), with containerd stopped by inject.sh:
#   node condition   Ready False  KubeletNotReady  container runtime is down
#   kubelet          Active: active (running)
#   containerd       Active: inactive (dead) ... Loaded: ...; enabled; ...
#   kubelet journal  ... dial unix /var/run/containerd/containerd.sock: connect: no such file or directory
#   crictl ps        ERRO ... dial unix /run/containerd/containerd.sock: connect: no such file or directory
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
service_is() { # <unit> <state>
  local o
  o="$(out_or_fail lab_on_node "$NODE" "systemctl is-active $1 || true")" || return 1
  [[ "$o" == "$2" ]]
}
containerd_enabled() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" 'systemctl is-enabled containerd || true')" || return 1
  [[ "$o" == enabled ]]
}
no_probe_pods_left() {
  local o
  o="$(out_or_fail kubectl get pods -n default -l k8s-break-fix-lab/probe -o name)" || return 1
  [[ -z "$o" ]]
}

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "${NODE} is NotReady" node_not_ready
}

diagnose() {
  local stopped since

  step D01 "What the control plane says"
  run "kubectl describe node ${NODE} | grep -A8 Conditions:"
  expect_out "KubeletNotReady +container runtime is down" "the kubelet reports: container runtime is down"
  expect_no_out "stopped posting node status" "the kubelet still posts node status (not the Lab 1 or Lab 2 problem)"

  step D02 "The kubelet service"
  run --on "$NODE" "systemctl status kubelet --no-pager | head -6"
  expect_out "Active: active \(running\)" "the kubelet itself is running"

  step D03 "What the kubelet says"
  # Only journal lines written since containerd stopped count: --since is
  # containerd's InactiveEnterTimestamp (node clock, as seconds since the epoch,
  # so no time zone is involved), so a line from an earlier injection never
  # passes this step. pipefail and no grep -m1, as in Lab 2: a journalctl
  # failure fails the step. In the video: --since "-3 min", without pipefail.
  # --timestamp=unix needs systemd >= 248 (Ubuntu 24.04 has 255): UNVERIFIED
  # on node01 until the first real self-test.
  if ! stopped="$(out_or_fail lab_on_node "$NODE" "systemctl show containerd -p InactiveEnterTimestamp --value --timestamp=unix")" ||
    [[ ! "$stopped" =~ ^@[0-9]+$ ]] ||
    ! since="$(date -u -d "$stopped" '+%Y-%m-%d %H:%M:%S UTC' 2>/dev/null)"; then
    fail "the time containerd stopped is known on ${NODE} (got '${stopped:-}')"
  else
    run --on "$NODE" --retry 5 "set -o pipefail; sudo journalctl -u kubelet --no-pager --since '${since}' | grep 'containerd.sock' | tail -n 1"
    if ((LAST_RC != 0)); then
      fail "the kubelet journal since containerd stopped could be read and mentions containerd.sock (exit ${LAST_RC})"
    else
      expect_out "dial unix /(var/)?run/containerd/containerd\.sock: connect: no such file or directory" \
        "since containerd stopped, the kubelet cannot reach containerd.sock"
    fi
  fi

  step D04 "The container runtime"
  run --on "$NODE" "systemctl status containerd --no-pager | head -6"
  expect_out "Active: inactive \(dead\)" "containerd is inactive (dead)"
  check "containerd is still enabled (stopped, not disabled)" containerd_enabled

  step D05 "Ask the runtime directly"
  run --on "$NODE" "sudo crictl ps"
  expect_error "crictl cannot talk to the runtime"
  expect_out "containerd\.sock: connect: no such file or directory" "the runtime socket is not there"
}

fix() {
  step F01 "Start containerd"
  run --on "$NODE" "sudo systemctl start containerd"
  expect_ok "containerd started"
  run --on "$NODE" --retry 5 "systemctl is-active containerd"
  expect_out "^active$" "containerd is active"

  step F02 "The runtime answers"
  run --on "$NODE" --retry 5 "sudo crictl ps"
  expect_ok "crictl talks to the runtime again"

  step F03 "The node comes back"
  check_within 90 "${NODE} is Ready again" node_ready_is True
  run "kubectl get nodes"
}

clean() {
  step C01 "Clean environment"
  check "containerd is active on ${NODE}" service_is containerd active
  check "containerd is enabled on ${NODE} (unchanged)" containerd_enabled
  check "the kubelet is active on ${NODE}" service_is kubelet active
  check_within 90 "${NODE} is Ready" node_ready_is True
  check "no lab test pods left in default" no_probe_pods_left
}

drill_main "${1:-}"
