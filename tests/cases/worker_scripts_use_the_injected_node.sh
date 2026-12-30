#!/usr/bin/env bash
# Without a node, verify.sh and reset.sh act on the node of the active injection, and
# another node is refused. Regression: they took node01, so with node02 broken
# verify.sh said RECOVERED about node01.
source "$(dirname "$0")/_lib.sh"
export VERIFY_INTERVAL=1 VERIFY_STABLE=0
for lab in kubelet-down kubelet-misconfig containerd-down cni-cross-node service-no-endpoints \
  coredns-broken service-wrong-targetport readiness-probe-failing kube-proxy-broken; do
  seed_corefile
  seed_active "$lab" node02
  rc=0; out="$("$R/scenarios/$lab/verify.sh" --once node01 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: verify refuses another node"
  grep -q "is on node02, not on node01" <<<"$out" || fail "$lab: unexpected output: $out"
  rc=0; out="$("$R/scenarios/$lab/reset.sh" node01 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: reset refuses another node"
  expect_eq "$(state_status)" active "$lab: still active"
  rc=0; out="$("$R/scenarios/$lab/verify.sh" --once 2>&1)" || rc=$?
  expect_eq "$rc" 0 "$lab: verify without a node: $out"
  expect_eq "$(state_status)" recovered "$lab: it marked the injection on node02"
done
seed_active kubelet-down node02
touch "$MOCK_STATE/service-stopped"
"$R/scenarios/kubelet-down/reset.sh" >/dev/null 2>&1 || fail "reset failed"
[[ -e "$MOCK_STATE/service-started" ]] || fail "reset without a node did not start the kubelet of node02"
ok "reset without a node repairs node02"
