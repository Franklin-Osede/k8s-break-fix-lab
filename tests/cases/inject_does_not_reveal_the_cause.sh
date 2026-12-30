#!/usr/bin/env bash
# What a learner sees after an injection (its output and the labels of the namespace)
# must not name the cause. Regression: the label was the scenario's name, and the last
# line explained the break.
source "$(dirname "$0")/_lib.sh"
seed_corefile
for lab in cni-cross-node service-no-endpoints coredns-broken service-wrong-targetport readiness-probe-failing kube-proxy-broken; do
  export MOCK_SSH_EXEC=0
  [[ "$lab" != cni-cross-node ]] || export MOCK_SSH_EXEC=1
  out="$("$R/scenarios/$lab/inject.sh" 2>&1)" || fail "$lab: inject failed: $out"
  ! grep -qiE 'proxy|coredns|corefile|vxlan|udp|selector|8080|/healthz|404|DNS' <<<"$out" || fail "$lab: the output gives it away: $out"
  expect_eq "$(cat "$MOCK_STATE/ns")" "$(scenario_label_of "$lab")" "$lab: neutral label"
  ! grep -q "$lab" "$MOCK_STATE/ns" || fail "$lab: the label is the name"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
