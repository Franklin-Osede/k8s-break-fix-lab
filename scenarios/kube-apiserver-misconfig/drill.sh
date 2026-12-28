#!/usr/bin/env bash
# Scripted walkthrough of the kube-apiserver-misconfig video, run by
# scripts/selftest.sh ON the control-plane node (the API server is down, so
# everything runs on this machine). Same commands and order as the video
# (kubectl instead of the k alias). In the video the fix is `sudo vim +24` on
# the manifest; here it is the equivalent sed.
# Wording checked on the real cluster (2026-12-27, controlplane, v1.37.2):
#   kubectl get nodes   The connection to the server <ip>:6443 was refused - did you specify the right host or port?
#   crictl ps -a        a NEW kube-apiserver container (new pod ID), Exited
#   crictl logs         Error: unknown flag: --etcd-server
#   manifest            24:    - --etcd-server=https://127.0.0.1:2379
# Right after inject.sh, crictl still lists the OLD containers and the newest
# log is the healthy API server shutting down ("Stopped listening on [::]:6443"),
# so D01 first waits until the newest container is the failing one.
# Usage: drill.sh <symptom|diagnose|fix|clean>   (no node: control-plane scenario)
# Functions are called indirectly by drill_main and check.
# shellcheck disable=SC2329
set -euo pipefail

MANIFEST=/etc/kubernetes/manifests/kube-apiserver.yaml
RECORDS=/var/lib/k8s-break-fix/kube-apiserver-misconfig

# shellcheck source=SCRIPTDIR/../../scripts/test/drill-lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/test/drill-lib.sh"

# --- silent checks ------------------------------------------------------------
# Every check returns 1 when the command fails (see out_or_fail).
# The newest kube-apiserver container is the failing one: its log has the
# unknown-flag error (an older, healthy container never logs it).
newest_apiserver_fails_on_flag() {
  local id o
  id="$(out_or_fail sudo -n crictl ps -a --name kube-apiserver -l -q)" || return 1
  [[ -n "$id" ]] || return 1
  o="$(sudo -n crictl logs "$id" 2>&1)" || return 1
  grep -q 'unknown flag: --etcd-server' <<<"$o"
}
api_ready() {
  local o
  o="$(out_or_fail kubectl get --raw=/readyz --request-timeout=5s)" || return 1
  [[ "$o" == ok ]]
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
  step S01 "The symptom"
  run "kubectl get nodes"
  expect_error "kubectl cannot talk to the cluster"
  expect_out "The connection to the server .*:6443 was refused" "the API server refuses the connection"
}

diagnose() {
  step D01 "The container"
  check_within 120 "the newest kube-apiserver container is the failing one" newest_apiserver_fails_on_flag
  run "sudo crictl ps -a --name kube-apiserver"
  expect_out "Exited +kube-apiserver" "a kube-apiserver container has exited"

  step D02 "The logs"
  run "sudo crictl logs \$(sudo crictl ps -a --name kube-apiserver -l -q) 2>&1 | tail -n 5"
  expect_out "unknown flag: --etcd-server" "the API server refuses an unknown flag: --etcd-server"

  step D03 "The manifest"
  run "sudo grep -n etcd-server ${MANIFEST}"
  expect_out "^[0-9]+: +- --etcd-server=" "the manifest has --etcd-server, without the s"
}

fix() {
  step F01 "Fix the flag"
  run "sudo sed -i 's|- --etcd-server=|- --etcd-servers=|' ${MANIFEST}"
  expect_ok "manifest edited"
  run "sudo grep -n etcd-server ${MANIFEST}"
  expect_out "^[0-9]+: +- --etcd-servers=" "the flag is --etcd-servers again"
  if fix_failed; then return 0; fi

  step F02 "The API server comes back"
  check_within 180 "the API server is ready" api_ready
  run "kubectl get --raw=/readyz"
  expect_out "^ok$" "readyz says ok"
  run "kubectl get nodes"
  expect_ok "kubectl lists the nodes again"
}

clean() {
  step C01 "Clean environment"
  check_within 180 "the API server is ready" api_ready
  check "no injection records left on the control plane" no_records_left
  check "no lab files in /etc/kubernetes/manifests" no_lab_files_in_manifests
}

drill_main "${1:-}"
