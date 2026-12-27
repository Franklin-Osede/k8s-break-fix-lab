#!/usr/bin/env bash
# Lab 10: the break is the missing rule for the ClusterIP, so the ClusterIP
# itself must answer again, not only the name "web" (which was seen resolving
# to 127.0.0.1 on the real cluster). Regression: verify only tried the name.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rm -f "$MOCK_STATE/proxy-affinity"
rc=0; out="$(MOCK_CLUSTERIP_DOWN=1 "$R/scenarios/kube-proxy-broken/verify.sh" --once)" || rc=$?
expect_eq "$rc" 1 "not fixed while the ClusterIP does not answer: $out"
grep -q "not its ClusterIP" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" recovered "state not recovered"
