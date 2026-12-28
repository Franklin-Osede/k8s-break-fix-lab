#!/usr/bin/env bash
# Scripted walkthrough of the kube-scheduler-misconfig video, run by
# scripts/selftest.sh ON the control-plane node. Same commands and order as the
# video (kubectl instead of the k alias). In the video the fix is `sudo vim` on
# the manifest; here it is the equivalent sed.
# Checked on the real cluster (2026-12-28, run
# kube-scheduler-misconfig-20261228T110559Z, v1.37.2):
#   describe pod        Events: <none>
#   get pods (system)   kube-scheduler-controlplane 0/1 Error right after inject
#                       (UNVERIFIED: CrashLoopBackOff some time later)
#   logs                "command failed" err="stat /etc/kubernetes/kube-scheduler.conf: no such file or directory"
#   manifest            16:    - --kubeconfig=/etc/kubernetes/kube-scheduler.conf
# Usage: drill.sh <symptom|diagnose|fix|clean>   (no node: control-plane scenario)
# Functions are called indirectly by drill_main and check.
# shellcheck disable=SC2329
set -euo pipefail

NS="break-fix-app"
MANIFEST=/etc/kubernetes/manifests/kube-scheduler.yaml
RECORDS=/var/lib/k8s-break-fix/kube-scheduler-misconfig
SCHEDULER="kube-scheduler-$(hostname)"

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"
# shellcheck source=SCRIPTDIR/lib-scheduler.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-scheduler.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when the command fails (see out_or_fail).
all_nodes_ready() {
  local o
  o="$(out_or_fail kubectl get nodes -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}')" || return 1
  [[ -n "$o" ]] && ! grep -vqx True <<<"$o"
}
scheduler_not_ready() {
  local o
  o="$(out_or_fail kubectl -n kube-system get pod "$SCHEDULER" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" || return 1
  [[ "$o" == False ]]
}
two_web_pods_running() {
  local o
  o="$(out_or_fail kubectl -n "$NS" get pods -l app=web -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}')" || return 1
  [[ "$o" == $'Running\nRunning' ]]
}
namespace_gone() {
  local o
  o="$(out_or_fail kubectl get namespace "$NS" --ignore-not-found -o name)" || return 1
  [[ -z "$o" ]]
}
no_test_pods_left() {
  local o
  o="$(out_or_fail kubectl -n default get pods -l k8s-break-fix-lab/probe -o name)" || return 1
  [[ -z "$o" ]]
}
no_records_left() {
  local o
  # An absent folder is fine; one that cannot be listed (or is no folder), or
  # sudo failing, is "could not look" (exit != 0).
  o="$(out_or_fail sudo -n sh -c "if [ -d '${RECORDS}' ]; then ls -A '${RECORDS}'; elif [ -e '${RECORDS}' ] || [ -L '${RECORDS}' ]; then exit 1; else ls -d /var/lib >/dev/null; fi")" || return 1
  [[ -z "$o" ]]
}
no_lab_files_in_manifests() {
  local o
  o="$(out_or_fail sudo -n ls -A /etc/kubernetes/manifests)" || return 1
  [[ -n "$o" ]] && ! grep -qE 'k8s-break-fix|\.orig|\.bak|\.restore' <<<"$o"
}

# --- phases ---------------------------------------------------------------------
symptom() {
  step S01 "The nodes"
  run "kubectl get nodes"
  check "all nodes are Ready" all_nodes_ready

  step S02 "The symptom"
  run "kubectl -n $NS get deployment web"
  expect_out "^web +1/2 " "only one of two replicas is ready"
  run "kubectl -n $NS get pods -o wide"
  expect_out " 1/1 +Running " "the old web pod still runs"
  expect_out " 0/1 +Pending .* <none> " "the new web pod is Pending, without a node"
}

diagnose() {
  local pending
  pending="$(kubectl -n "$NS" get pods -l app=web --field-selector=status.phase=Pending -o jsonpath='{.items[0].metadata.name}')"

  step D01 "The Pending pod"
  run "kubectl -n $NS describe pod ${pending} | tail -n 8"
  expect_out "^Events: +<none>" "no events: no scheduler has looked at the pod"

  step D02 "The scheduler"
  check_within 90 "the scheduler pod is not Ready" scheduler_not_ready
  run "kubectl -n kube-system get pods -l component=kube-scheduler"
  expect_out "^${SCHEDULER} +0/1 +(CrashLoopBackOff|Error)" "the scheduler container keeps failing"

  step D03 "The logs"
  run --retry 5 "kubectl -n kube-system logs ${SCHEDULER} --tail=5"
  expect_out "/etc/kubernetes/kube-scheduler\.conf: no such file or directory" "the scheduler looks for a file that does not exist"

  step D04 "The manifest and the real file"
  run "sudo grep -n -- --kubeconfig ${MANIFEST}"
  expect_out "^[0-9]+: +- --kubeconfig=/etc/kubernetes/kube-scheduler\.conf$" "the manifest points to kube-scheduler.conf"
  run "sudo ls /etc/kubernetes"
  expect_ok "the folder can be listed"
  expect_out "^scheduler\.conf$" "the file is called scheduler.conf"
  expect_no_out "^kube-scheduler\.conf$" "there is no kube-scheduler.conf"
}

fix() {
  step F01 "Fix the path"
  run "sudo sed -i 's|- --kubeconfig=/etc/kubernetes/kube-scheduler.conf|- --kubeconfig=/etc/kubernetes/scheduler.conf|' ${MANIFEST}"
  expect_ok "manifest edited"
  run "sudo grep -n -- --kubeconfig ${MANIFEST}"
  expect_out "^[0-9]+: +- --kubeconfig=/etc/kubernetes/scheduler\.conf$" "the path is scheduler.conf again"
  if fix_failed; then return 0; fi

  step F02 "The scheduler comes back"
  check_within 120 "the scheduler is Ready" scheduler_ready
  run "kubectl -n kube-system get pods -l component=kube-scheduler"
  expect_out "^${SCHEDULER} +1/1 +Running" "the scheduler runs"
  check_within 120 "both web pods run" two_web_pods_running
  run "kubectl -n $NS get pods -o wide"
  expect_no_out "Pending" "no pod is Pending"
}

clean() {
  step C01 "Clean environment"
  check_within 120 "namespace ${NS} is gone" namespace_gone
  check_within 60 "the scheduler is Ready" scheduler_ready
  check_within 30 "no test pods left" no_test_pods_left
  check "no injection records left on the control plane" no_records_left
  check "no lab files in /etc/kubernetes/manifests" no_lab_files_in_manifests
}

drill_main "${1:-}"
