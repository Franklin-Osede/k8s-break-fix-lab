#!/usr/bin/env bash
# Scripted walkthrough of the kubelet-misconfig video, run by scripts/selftest.sh.
# Same commands and order as the video (kubectl instead of the k alias). In the
# video the fix is an edit in vim; here it is the equivalent sed.
# Usage: drill.sh <symptom|diagnose|fix|clean> [node]   (default node: node01)
# Functions are called indirectly by drill_main and check; upper-case values
# come from load_vars.
# shellcheck disable=SC2329,SC2153
set -euo pipefail

NODE="${2:-node01}"
CONFIG=/var/lib/kubelet/config.yaml
RECORDS=/var/lib/k8s-break-fix/kubelet-misconfig

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

# Escapes a literal string for use in an ERE (expect_out).
ere_escape() { sed 's/[][\\.^$*+?(){}|]/\\&/g' <<<"$1"; }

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
kubelet_active() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" 'systemctl is-active kubelet || true')" || return 1
  [[ "$o" == active ]]
}
kubelet_restarting() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" 'systemctl show kubelet -p NRestarts --value')" || return 1
  [[ "$o" =~ ^[0-9]+$ && "$o" -gt 0 ]]
}
# The CA file named in the kubelet config exists on the node.
ca_file_exists() {
  local path o
  path="$(out_or_fail lab_on_node "$NODE" "sudo -n grep -m1 clientCAFile: ${CONFIG}")" || return 1
  path="${path##* }"
  [[ -n "$path" ]] || return 1
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n sh -c 'if [ -f ${path} ]; then echo yes; else echo no; fi'")" || return 1
  [[ "$o" == yes ]]
}
no_records() {
  local o
  o="$(out_or_fail lab_on_node "$NODE" "sudo -n sh -c 'if [ -e /var/lib/k8s-break-fix/kubelet-misconfig/injected.sha256 ] || [ -e /var/lib/k8s-break-fix/kubelet-misconfig/config.yaml.orig ] || [ -e /var/lib/k8s-break-fix/kubelet-misconfig/swapped_at ]; then echo present; else echo absent; fi'")" || return 1
  [[ "$o" == absent ]]
}

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "${NODE} is NotReady" node_not_ready
}

diagnose() {
  local path

  step D01 "What the control plane says"
  run "kubectl describe node ${NODE} | grep -A8 Conditions:"
  expect_out "stopped posting node status" "the kubelet stopped posting node status"

  step D02 "The kubelet service"
  run --on "$NODE" "systemctl status kubelet --no-pager | head -6"
  expect_out "activating \(auto-restart\)|failed" "the kubelet is not running: it keeps restarting"
  check "systemd has restarted the kubelet" kubelet_restarting

  step D03 "Why it fails"
  # Only journal lines written since the broken config went live count:
  # --since is swapped_at, recorded on the node (node clock) by inject.sh right
  # before the swap and the kubelet restart, so a line from an earlier
  # injection can never pass this step. The error must name the exact path the
  # config holds, not just any missing file.
  # Wording checked on the real cluster (2026-12-21, kubelet v1.37.2):
  #   "command failed" err="failed to run Kubelet: open <path>: no such file or directory"
  local since cfg broken
  if ! since="$(out_or_fail lab_on_node "$NODE" "sudo -n cat ${RECORDS}/swapped_at")" ||
    [[ ! "$since" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}\ UTC$ ]]; then
    fail "the time the broken config went live is recorded on ${NODE} (got '${since:-}')"
  elif ! cfg="$(out_or_fail lab_on_node "$NODE" "sudo -n cat ${CONFIG}")" ||
    ! broken="$(awk '$1 == "clientCAFile:" {print $2; exit}' <<<"$cfg")" || [[ -z "$broken" ]]; then
    fail "the configured clientCAFile can be read on ${NODE}"
  else
    # pipefail: a journalctl failure fails the step even if it printed a
    # matching line first. No grep -m1: grep and tail read everything, so
    # journalctl never gets SIGPIPE. (In the video, without set -o pipefail.)
    run --on "$NODE" --retry 5 "set -o pipefail; sudo journalctl -u kubelet --no-pager --since '${since}' | grep 'failed to run Kubelet' | tail -n 1"
    if ((LAST_RC != 0)); then
      fail "the kubelet journal since the injection could be read and has the error (exit ${LAST_RC})"
    else
      expect_out "failed to run Kubelet: open $(ere_escape "$broken"): no such file or directory" \
        "since the injection, the kubelet fails because it cannot open ${broken}"
    fi
  fi

  step D04 "The kubelet configuration"
  run --on "$NODE" "sudo grep -n clientCAFile ${CONFIG}"
  expect_out "clientCAFile: " "the config names a client CA file"
  path="$(awk '{print $NF}' <<<"$LAST_OUT")"
  save_var BROKEN_PATH "$path"
  run --on "$NODE" "ls -l ${path}"
  expect_error "the configured file does not exist"
  run --on "$NODE" "ls -l ${path%x}"
  expect_ok "the real CA file is ${path%x} (the configured path has an extra x)"
}

fix() {
  step F01 "Fix the path"
  # In the video: sudo vim +<line> config.yaml, then $ x :wq (drop the extra x).
  run --on "$NODE" "sudo sed -i 's|^\\([[:space:]]*clientCAFile:[[:space:]]*${BROKEN_PATH%x}\\)x\$|\\1|' ${CONFIG}"
  expect_ok "config edited"
  run --on "$NODE" "sudo grep -n clientCAFile ${CONFIG}"
  expect_out "clientCAFile: ${BROKEN_PATH%x}$" "the config points to the real CA file"
  if fix_failed; then return 0; fi

  step F02 "Restart the kubelet"
  run --on "$NODE" "sudo systemctl restart kubelet"
  expect_ok "kubelet restarted"
  run --on "$NODE" --retry 5 "systemctl is-active kubelet"
  expect_out "^active$" "the kubelet is active"

  step F03 "The node comes back"
  check_within 90 "${NODE} is Ready again" node_ready_is True
  run "kubectl get nodes"
}

clean() {
  step C01 "Clean environment"
  check "the kubelet is active on ${NODE}" kubelet_active
  check "the configured client CA file exists" ca_file_exists
  check_within 90 "${NODE} is Ready" node_ready_is True
  check "no injection records left on ${NODE}" no_records
}

drill_main "${1:-}"
